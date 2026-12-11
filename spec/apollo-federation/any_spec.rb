# frozen_string_literal: true

require 'spec_helper'
require 'apollo-federation/any'
require 'action_controller'

RSpec.describe ApolloFederation::Any do
  it 'converts the keys to symbols' do
    expect(
      described_class.coerce_input({ 'one' => 1, 'two' => 2, '__typename' => 'Thing' }, nil),
    ).to eql(one: 1, two: 2, __typename: 'Thing')
  end

  it 'converts ActionController::Parameters' do
    params = ActionController::Parameters.new(
      'one' => 1, 'two' => 2, '__typename' => 'Thing',
    )
    expect(
      described_class.coerce_input(params, nil),
    ).to eql(one: 1, two: 2, __typename: 'Thing')
  end

  it 'raises a CoercionError for values that are not objects' do
    ['abc', 1, [1, 2], nil].each do |value|
      expect { described_class.coerce_input(value, nil) }.to raise_error(
        GraphQL::CoercionError, '_Any must be an object with a __typename field',
      )
    end
  end
end
