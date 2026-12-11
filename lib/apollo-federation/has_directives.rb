# frozen_string_literal: true

module ApolloFederation
  module HasDirectives
    def add_directive(name:, arguments: nil)
      own_federation_directives << { name: name, arguments: arguments }
    end

    def federation_directives
      if is_a?(Class)
        # Own directives come first, then inherited ones. A directive with the same name
        # and arguments as an earlier one (own or inherited) is dropped, so it prints one
        # time only.
        (own_federation_directives + find_inherited_value(:federation_directives, [])).uniq do |directive|
          [directive[:name], directive[:arguments]]
        end
      else
        own_federation_directives
      end
    end

    def own_federation_directives
      @own_federation_directives ||= []
    end
  end
end
