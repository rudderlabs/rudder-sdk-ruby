# frozen_string_literal: true

require 'spec_helper'

module Rudder
  class Analytics
    describe Analytics do
      let(:analytics) { Rudder::Analytics.new :write_key => WRITE_KEY, :data_plane_url => URI, :stub => true }

      it 'declares the supported queue and event methods on the public class' do
        methods = %i[track identify alias group page screen flush queued_messages test_queue]
        expect(described_class.public_instance_methods - Object.public_instance_methods).to match_array(methods)
        expect(analytics).not_to respond_to(:logger)
      end

      it 'does not forward internal helpers or new client methods' do
        client = analytics.instance_variable_get(:@client)
        client.define_singleton_method(:internal_only) { true }
        expect(analytics).not_to respond_to(:internal_only)
        expect(analytics).not_to respond_to(:symbolize_keys)
        expect { analytics.internal_only }.to raise_error(NoMethodError)
      end

      describe '#track' do
        it 'errors without an event' do
          expect { analytics.track(:user_id => 'user') }.to raise_error(ArgumentError)
        end

        it 'errors without user_id or anonymous_id' do
          expect { analytics.track :event => 'event' }.to raise_error(ArgumentError)
          expect { analytics.track :event => 'event', user_id: '' }.to raise_error(ArgumentError)
          expect { analytics.track :event => 'event', anonymous_id: '' }.to raise_error(ArgumentError)
          expect { analytics.track :event => 'event', user_id: '1234' }.to_not raise_error(ArgumentError)
          expect { analytics.track :event => 'event', anonymous_id: '2345' }.to_not raise_error(ArgumentError)
        end

        it 'does not error with the required options' do
          expect do
            analytics.track Queued::TRACK
            analytics.flush
          end.to_not raise_error
        end
      end

      describe '#identify' do
        it 'errors without user_id or anonymous_id' do
          expect { analytics.identify :traits => {} }.to raise_error(ArgumentError)
          expect { analytics.identify :traits => {}, user_id: '1234' }.to_not raise_error(ArgumentError)
          expect { analytics.identify :traits => {}, anonymous_id: '2345' }.to_not raise_error(ArgumentError)
        end

        it 'does not error with the required options' do
          analytics.identify Queued::IDENTIFY
          analytics.flush
        end
      end

      describe '#alias' do
        it 'errors without previous_id' do
          expect { analytics.alias :user_id => 1234 }.to raise_error(ArgumentError)
        end

        it 'errors without user_id or anonymous_id' do
          expect { analytics.alias :previous_id => 'foo' }.to raise_error(ArgumentError)
          expect { analytics.alias :previous_id => 'foo', user_id: '1234' }.to_not raise_error(ArgumentError)
          expect { analytics.alias :previous_id => 'foo', anonymous_id: '2345' }.to_not raise_error(ArgumentError)
        end

        it 'does not error with the required options' do
          expect do
            analytics.alias ALIAS
            analytics.flush
          end.to_not raise_error
        end
      end

      describe '#group' do
        it 'errors without group_id' do
          expect { analytics.group :user_id => 'foo' }.to raise_error(ArgumentError)
        end

        it 'errors without user_id or anonymous_id' do
          expect { analytics.group :group_id => 'foo' }.to raise_error(ArgumentError)
          expect { analytics.group :group_id => 'foo', user_id: '1234' }.to_not raise_error(ArgumentError)
          expect { analytics.group :group_id => 'foo', anonymous_id: '2345' }.to_not raise_error(ArgumentError)
        end

        it 'does not error with the required options' do
          expect do
            analytics.group Queued::GROUP
            analytics.flush
          end.to_not raise_error
        end
      end

      describe '#page' do
        it 'errors without user_id or anonymous_id' do
          expect { analytics.page :name => 'foo' }.to raise_error(ArgumentError)
          expect { analytics.page :name => 'foo', user_id: '1234' }.to_not raise_error(ArgumentError)
          expect { analytics.page :name => 'foo', anonymous_id: '2345' }.to_not raise_error(ArgumentError)
        end

        it 'does not error with the required options' do
          expect do
            analytics.page Queued::PAGE
            analytics.flush
          end.to_not raise_error
        end
      end

      describe '#screen' do
        it 'errors without user_id or anonymous_id' do
          expect { analytics.screen :name => 'foo' }.to raise_error(ArgumentError)
          expect { analytics.screen :name => 'foo', user_id: '1234' }.to_not raise_error(ArgumentError)
          expect { analytics.screen :name => 'foo', anonymous_id: '2345' }.to_not raise_error(ArgumentError)
        end

        it 'does not error with the required options' do
          expect do
            analytics.screen Queued::SCREEN
            analytics.flush
          end.to_not raise_error
        end
      end

      describe '#flush' do
        it 'flushes without error' do
          expect do
            analytics.identify Queued::IDENTIFY
            analytics.flush
          end.to_not raise_error
        end
      end

      describe '#respond_to?' do
        it 'responds to all public instance methods of Rudder::Analytics::Client' do
          expect(analytics).to respond_to(*Rudder::Analytics::Client.public_instance_methods(false))
        end
      end

      describe 'delegation' do
        it 'defines the public instance methods of Rudder::Analytics::Client, not only method_missing' do
          expect(Rudder::Analytics.public_instance_methods(false)).to include(*Rudder::Analytics::Client.public_instance_methods(false))
        end

        it 'forwards the arguments to the client' do
          client = analytics.instance_variable_get(:@client)
          expect(client).to receive(:track).with(Queued::TRACK)
          analytics.track Queued::TRACK
        end
      end

      describe '#method' do
        Rudder::Analytics::Client.public_instance_methods(false).each do |public_method|
          it "returns a Method object with '#{public_method}' as argument" do
            expect(analytics.method(public_method).class).to eq(Method)
          end
        end
      end

      describe '#test_queue' do
        context 'when not in mode' do
          let(:analytics) { Rudder::Analytics.new :write_key => WRITE_KEY, :data_plane_url => 'data_plane_url', :stub => true, :test => true }

          it 'returns TestQueue' do
            expect(analytics.test_queue).to be_a(TestQueue)
          end

          it 'returns event' do
            analytics.track Queued::TRACK
            expect(analytics.test_queue[0]).to include(Requested::TRACK)
            expect(analytics.test_queue.track[0]).to include(Requested::TRACK)
          end
        end

        context 'when not in test mode' do
          let(:analytics) { Rudder::Analytics.new :write_key => WRITE_KEY, :data_plane_url => 'data_plane_url', :stub => true, :test => false }

          it 'errors when not in test mode' do
            expect(analytics.instance_variable_get(:@test)).to be_falsey
            expect { analytics.test_queue }.to raise_error(
              RuntimeError, 'Test queue only available when setting :test to true.'
            )
          end
        end
      end
    end
  end
end
