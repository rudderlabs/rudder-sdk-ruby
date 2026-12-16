# frozen_string_literal: true

require 'spec_helper'
require 'isolated/json_example'

unless RUBY_PLATFORM == 'java'
  describe 'with oj' do
    before do
      require 'oj'
      Oj.mimic_JSON
    end

    include_examples 'message_batch_json'
  end
end
