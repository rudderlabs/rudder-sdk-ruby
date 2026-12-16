# frozen_string_literal: true

require 'spec_helper'
require 'rudder-sdk-ruby'

RSpec.describe Rudder::SyncAnalytics do
  let(:options) { { :write_key => 'key', :data_plane_url => 'https://example.test', :stub => true } }
  let(:client) { described_class.new(options) }

  { :track => { :event => 'click' }, :identify => {}, :alias => { :previous_id => 'old' },
    :page => { :name => 'home' }, :screen => { :name => 'home' }, :group => { :group_id => 'g' } }.each do |type, attrs|
    it "returns delivery status for #{type}" do
      expect(Net::HTTP).not_to receive(:start)
      response = client.public_send(type, attrs.merge(:user_id => 'u'))
      expect(response).to be_a(Rudder::Analytics::Response)
      expect(response).to be_success
      expect(client.flush).to be_nil
    end
  end

  it 'sends a single batch with batch overrides applied before the hook' do
    transport = double(:shutdown => nil)
    allow(Rudder::Analytics::Transport).to receive(:new).and_return(transport)
    options[:before_enqueue] = proc { |event| event unless event[:event] == 'skip' }
    expect(transport).to receive(:send).once do |key, batch|
      expect(key).to eq('key')
      expect(batch.messages.map { |m| m[:type] }).to eq(%w[identify track])
      expect(batch.messages.last[:context]).to include(:locale => 'en', :ip => '127.0.0.1', :library => a_kind_of(Hash))
      expect(batch.messages.last[:integrations]).to eq(:All => false)
      Rudder::Analytics::Response.new(202)
    end
    response = client.batch do |b|
      b.context = { :locale => 'en' }
      b.integrations = { :All => false }
      b.identify(:user_id => 'u')
      b.track(:user_id => 'u', :event => 'skip')
      b.track(:user_id => 'u', :event => 'click', :context => { :locale => 'fr', :ip => '127.0.0.1' }, :integrations => { :All => true })
    end
    expect(response.status).to eq(202)
    expect(transport).to have_received(:shutdown)
  end

  it 'distinguishes a dropped event or all-dropped manual batch from an empty block' do
    options[:before_enqueue] = proc {}
    expect(Rudder::Analytics::Transport).not_to receive(:new)
    single = client.track(:user_id => 'u', :event => 'test')
    expect([single.kind, single.status, single.attempts, single.success?]).to eq([:dropped, 0, 0, false])
    batch_result = client.batch do |b|
      b.identify(:user_id => 'u')
      b.track(:user_id => 'u', :event => 'test')
    end
    expect([batch_result.kind, batch_result.status, batch_result.attempts, batch_result.success?]).to eq([:dropped, 0, 0, false])
    expect { client.batch { nil } }.to raise_error(ArgumentError)
  end

  it 'keeps batch messages internal and rejects non-Hash event input with ArgumentError' do
    expect(Rudder::Analytics::Transport).not_to receive(:new)
    expect { client.track(nil) }.to raise_error(ArgumentError)
    expect { client.identify('bad') }.to raise_error(ArgumentError)
    expect { client.batch { |b| b.track(nil) } }.to raise_error(ArgumentError)
    expect do
      client.batch do |b|
        expect(b).not_to respond_to(:messages)
      end
    end.to raise_error(ArgumentError, /at least one action/)
  end

  it 'rejects invalid and oversized events before sending' do
    expect(Rudder::Analytics::Transport).not_to receive(:new)
    expect { client.track(:user_id => 'u') }.to raise_error(ArgumentError)
    expect { client.track(:user_id => 'u', :event => 'é' * 20_000) }.to raise_error(ArgumentError)
    expect do
      client.batch { |b| 18.times { b.track(:user_id => 'u', :event => 'x' * 30_000) } }
    end.to raise_error(ArgumentError, /batch size/)
  end

  it 'checks event size again when caller-owned fields change before the batch closes' do
    properties = { :note => 'small' }
    expect(Rudder::Analytics::Transport).not_to receive(:new)
    expect do
      client.batch do |batch|
        batch.track(:user_id => 'u', :event => 'click', :properties => properties)
        properties[:note] = 'é' * 20_000
      end
    end.to raise_error(ArgumentError, /message.*size/)
  end

  it 'rejects options from other delivery profiles at construction' do
    %i[batch_size max_queue_size on_error on_error_with_messages test max_retries logger http_options retry_enabled respect_retry_after].each do |key|
      expect { described_class.new(options.merge(key => false)) }.to raise_error(ArgumentError, /#{key}/)
      expect { described_class.new(options.merge(key => nil)) }.to raise_error(ArgumentError, /#{key}/)
    end
    expect { Rudder::Analytics.new(options.merge(:max_blocking_retry_delay => 100)) }.to raise_error(ArgumentError)
  end

  it 'rejects excessive nesting in the final batch before opening a connection' do
    expect(Rudder::Analytics::Transport).not_to receive(:new)
    value = 98.times.reduce(1) { |nested, _| [nested] }
    expect { client.track(:user_id => 'u', :event => 'click', :properties => { :v => value }) }.to raise_error(ArgumentError)
  end

  it 'applies hook error handling per event when only the envelope exceeds the nesting limit' do
    nested = 97.times.reduce(1) { |value, _| [value] }
    hook = lambda do |event|
      event[:properties] = { v: nested } if event[:event] == 'second'
      event
    end
    %i[send drop].each do |policy|
      selected = nil
      transport = double(:shutdown => nil)
      allow(Rudder::Analytics::Transport).to receive(:new).and_return(transport)
      allow(transport).to receive(:send) do |_, batch|
        selected = batch.messages
        Rudder::Analytics::Response.new(200)
      end
      direct = described_class.new(options.merge(before_enqueue: hook, before_enqueue_on_error: policy))
      result = direct.batch do |batch|
        batch.track(user_id: 'u', event: 'first')
        batch.track(user_id: 'u', event: 'second', properties: { v: 'original' })
      end
      expect(result).to be_success
      expect(selected.map { |event| event[:event] }).to eq(policy == :send ? %w[first second] : %w[first])
      expect(selected.last.dig(:properties, :v)).to eq('original') if policy == :send
    end
  end

  it 'keeps oversized hook results on the direct size error path' do
    hook = ->(event) { event.merge(properties: { value: 'x' * 33_000 }) }
    %i[send drop].each do |policy|
      direct = described_class.new(options.merge(before_enqueue: hook, before_enqueue_on_error: policy))
      expect { direct.track(user_id: 'u', event: 'click') }.to raise_error(ArgumentError, /size/)
    end
  end

  it 'exposes the final batch traits to the hook' do
    observed = []
    options[:before_enqueue] = proc do |event|
      observed << event.dig(:context, :traits, :plan)
      event
    end
    client.batch do |batch|
      batch.context = { :traits => { :plan => 'batch' } }
      batch.identify(:user_id => 'u', :traits => { :plan => 'event' })
    end
    expect(observed).to eq(['batch'])
  end
end
