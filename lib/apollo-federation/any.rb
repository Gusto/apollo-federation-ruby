# frozen_string_literal: true

require 'graphql'

module ApolloFederation
  class Any < GraphQL::Schema::Scalar
    graphql_name '_Any'

    def self.coerce_input(value, _ctx)
      unless value.respond_to?(:each_pair)
        raise GraphQL::CoercionError, '_Any must be an object with a __typename field'
      end

      # TODO: Should we convert it to a Mash-like object?
      result = {}

      # `value` can be an ActionController::Parameters instance
      value.each_pair do |key, val|
        result[key.to_sym] = val
      end

      result
    end
  end
end
