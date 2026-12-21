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
        field(:_entities, [entity_type, { null: true }], null: false, **entities_field_options) do
          argument :representations, [Any], required: true
        end
      end

      def _entities(context, representations:)
        build_entities(context, representations)
      end

      def resolve_entities_for_next(context, representations:)
        final_result = build_entities(context, representations).value
        # Resolving the outer Lazy doesn't resolve each entry: a per-reference resolve_reference
        # lazy value comes back wrapped in its own Lazy from the after_lazy call in build_entities.
        final_result.map { |entry| entry.is_a?(GraphQL::Execution::Lazy) ? entry.value : entry }
      end

      private

      def build_entities(context, representations)
        final_result = Array.new(representations.size)
        grouped_references_with_indices =
          representations
          .map
          .with_index { |r, i| [r, i] }
          .group_by { |(r, _i)| r[:__typename] }

        maybe_lazies = grouped_references_with_indices.map do |typename, references_with_indices|
          indices = references_with_indices.map(&:last)

          type = entity_type(context, typename)
          # TODO: What if the type is an interface?
          type_class = class_of_type(type)
          references = normalize_reference_keys(type_class, references_with_indices.map(&:first))
          results = load_references(type_class, references, context)

          context.schema.after_lazy(results) do |resolved_results|
            resolved_results.zip(indices).each do |result, i|
              final_result[i] = context.schema.after_lazy(result) do |resolved_value|
                # TODO: This isn't 100% correct: if (for some reason) 2 different resolve_reference
                # calls return the same object, it might not have the right type
                # Right now, apollo-federation just adds a __typename property to the result,
                # but I don't really like the idea of modifying the resolved object
                context[resolved_value] = type
                resolved_value
              end
            end
          end
        end

        # Make sure we've resolved the outer level of lazies so we can return an array with a possibly lazy
        # entry for each requested entity
        GraphQL::Execution::Lazy.all(maybe_lazies).then do
          final_result
        end
      end

      def entity_type(context, typename)
        # TODO: Use warden or schema?
        type = context.warden.get_type(typename)
        if type.nil? || type.kind != GraphQL::TypeKinds::OBJECT
          # TODO: Raise a specific error class?
          raise "The _entities resolver tried to load an entity for type \"#{typename}\", " \
                'but no object type of that name was found in the schema'
        end

        type
      end

      def normalize_reference_keys(type_class, references)
        return references unless type_class.underscore_reference_keys

        references.map do |reference|
          reference.transform_keys do |key|
            GraphQL::Schema::Member::BuildType.underscore(key.to_s).to_sym
          end
        end
      end

      def load_references(type_class, references, context)
        if type_class.respond_to?(:resolve_references)
          type_class.resolve_references(references, context)
        elsif type_class.respond_to?(:resolve_reference)
          references.map { |reference| type_class.resolve_reference(reference, context) }
        else
          references
        end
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
