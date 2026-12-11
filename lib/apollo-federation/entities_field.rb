# frozen_string_literal: true

require 'graphql'
require 'apollo-federation/any'
require 'apollo-federation/next_execution_support'

module ApolloFederation
  module EntitiesField
    def self.included(base)
      base.extend(ClassMethods)
    end

    module ClassMethods
      def define_entities_field(possible_entities)
        # If there are any "entities", define the Entity union and and the Query._entities field
        return if possible_entities.empty?

        entity_type = Class.new(Entity) do
          possible_types(*possible_entities)
        end

        # resolve_static so Next dispatches to resolve_entities_for_next, not root_value; a
        # separate method from _entities since Next needs a fully-synced Array, not a Lazy.
        if ApolloFederation::RESOLVE_STATIC_SUPPORTED
          entities_field_options = { resolve_static: :resolve_entities_for_next }
        else
          entities_field_options = {}
        end
        field(:_entities, [entity_type, null: true], null: false, **entities_field_options) do
          argument :representations, [Any], required: true
        end
      end

      def _entities(context, representations:)
        Resolver.build_entities(context, representations)
      end

      def resolve_entities_for_next(context, representations:)
        final_result = Resolver.build_entities(context, representations).value
        # Resolving the outer Lazy doesn't resolve each entry: a per-reference resolve_reference
        # lazy value comes back wrapped in its own Lazy from the after_lazy call in build_entities.
        # Next doesn't rescue a per-entry ExecutionError the way classic does, so return it as the
        # entry's value; Next reports it at that index.
        final_result.map do |entry|
          if entry.is_a?(GraphQL::Execution::Lazy)
            begin
              entry.value
            rescue GraphQL::ExecutionError => e
              e
            end
          else
            entry
          end
        end
      end
    end

    # Internal helpers for _entities. They are in a separate module, not in ClassMethods, because
    # ClassMethods is extended onto the user's Query class: a helper there could clash with a
    # method of the app or of graphql-ruby.
    module Resolver
      module_function

      def build_entities(context, representations)
        final_result = Array.new(representations.size)
        grouped_references_with_indices = group_valid_representations(context, representations, final_result)

        maybe_lazies = grouped_references_with_indices.map do |type, references_with_indices|
          resolve_group(context, type, references_with_indices, final_result)
        end

        # Make sure we've resolved the outer level of lazies so we can return an array with a possibly lazy
        # entry for each requested entity
        GraphQL::Execution::Lazy.all(maybe_lazies).then do
          final_result
        end
      end

      # Resolves the references of one type into final_result. Returns a Lazy if the group's results
      # are lazy. A GraphQL::ExecutionError from resolve_references goes only to this group's slots.
      def resolve_group(context, type, references_with_indices, final_result)
        references = references_with_indices.map(&:first)
        indices = references_with_indices.map(&:last)

        # TODO: What if the type is an interface?
        type_class = class_of_type(type)

        if type_class.underscore_reference_keys
          references.map! do |reference|
            reference.transform_keys do |key|
              GraphQL::Schema::Member::BuildType.underscore(key.to_s).to_sym
            end
          end
        end

        begin
          results = call_resolvers(type_class, references, context)
        rescue GraphQL::ExecutionError => e
          set_group_error(final_result, indices, e)
          return nil
        end

        group_lazy = context.schema.after_lazy(results) do |resolved_results|
          resolved_results.zip(indices).each do |result, i|
            final_result[i] = context.schema.after_lazy(result) do |resolved_value|
              # resolve_references can return one error object for several items. Each slot needs
              # its own copy: graphql-ruby sets the path on the error.
              next resolved_value.dup if resolved_value.is_a?(GraphQL::ExecutionError)

              # TODO: This isn't 100% correct: if (for some reason) 2 different resolve_reference
              # calls return the same object, it might not have the right type
              # Right now, apollo-federation just adds a __typename property to the result,
              # but I don't really like the idea of modifying the resolved object
              context[resolved_value] = type
              resolved_value
            end
          end
        end

        rescue_group_lazy(group_lazy, final_result, indices)
      end

      def call_resolvers(type_class, references, context)
        if type_class.respond_to?(:resolve_references)
          type_class.resolve_references(references, context)
        elsif type_class.respond_to?(:resolve_reference)
          references.map { |reference| resolve_one_reference(type_class, reference, context) }
        else
          references
        end
      end

      # A lazy resolve_references that raises would otherwise fail the whole field. Rescue it here
      # so only this group's slots get the error. This doesn't sync anything early, so lazies from
      # different groups still batch.
      def rescue_group_lazy(group_lazy, final_result, indices)
        return group_lazy unless group_lazy.is_a?(GraphQL::Execution::Lazy)

        GraphQL::Execution::Lazy.new do
          begin
            group_lazy.value
          rescue GraphQL::ExecutionError => e
            set_group_error(final_result, indices, e)
            nil
          end
        end
      end

      # Puts an error in final_result for each representation that can't be resolved, and returns
      # the rest as { type => [[reference, index], ...] } in order of first appearance.
      def group_valid_representations(context, representations, final_result)
        types_by_typename = {}
        grouped = {}

        representations.each_with_index do |reference, i|
          typename = reference[:__typename]

          unless typename.is_a?(String)
            final_result[i] = GraphQL::ExecutionError.new('Representation is missing a __typename')
            next
          end

          type = (types_by_typename[typename] ||= entity_type_or_error(typename, context))
          if type.is_a?(GraphQL::ExecutionError)
            # Each slot needs its own error object: graphql-ruby sets the path on the error.
            final_result[i] = type.dup
          else
            (grouped[type] ||= []) << [reference, i]
          end
        end

        grouped
      end

      # Returns the object type for an _entities representation's __typename, or raises a
      # GraphQL::ExecutionError if the type can't be loaded as an entity.
      def entity_type_for(typename, context)
        # TODO: Use warden or schema?
        type = context.warden.get_type(typename)
        if type.nil? || type.kind != GraphQL::TypeKinds::OBJECT
          # TODO: Raise a specific error class?
          raise GraphQL::ExecutionError,
                "The _entities resolver tried to load an entity for type \"#{typename}\"," \
                ' but no object type of that name was found in the schema'
        end

        entity_union = context.warden.get_type('_Entity')
        unless entity_union && context.warden.possible_types(entity_union).include?(type)
          raise GraphQL::ExecutionError,
                "The _entities resolver tried to load an entity for type \"#{typename}\"," \
                ' but that type is not an entity (it is not a member of the _Entity union)'
        end

        type
      end

      def entity_type_or_error(typename, context)
        entity_type_for(typename, context)
      rescue GraphQL::ExecutionError => e
        e
      end

      def resolve_one_reference(type_class, reference, context)
        type_class.resolve_reference(reference, context)
      rescue GraphQL::ExecutionError => e
        e
      end

      def set_group_error(final_result, indices, error)
        # Each slot needs its own error object: graphql-ruby sets the path on the error.
        indices.each { |i| final_result[i] = error.dup }
      end

      def class_of_type(type)
        if defined?(GraphQL::ObjectType) && type.is_a?(GraphQL::ObjectType)
          type.metadata[:type_class]
        else
          type
        end
      end
    end

    def _entities(representations:)
      self.class._entities(context, representations: representations)
    end
  end
end
