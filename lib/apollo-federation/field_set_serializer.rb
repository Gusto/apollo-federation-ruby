# frozen_string_literal: true

require 'graphql'

module ApolloFederation
  module FieldSetSerializer
    extend self

    def serialize(fields, camelize: true)
      case fields
      when Hash
        fields.map do |field, nested_selections|
          "#{serialize_name(field, camelize)} { #{serialize(nested_selections, camelize: camelize)} }"
        end.join(' ')
      when Array
        fields.map do |field|
          serialize(field, camelize: camelize)
        end.join(' ')
      when Symbol, String
        serialize_name(fields, camelize)
      else
        raise ArgumentError, "Unexpected field set type: #{fields.class}"
      end
    end

    private

    # A Symbol is one field name. A String is a FieldSet fragment, which can hold arguments,
    # aliases and inline fragments, so only the field names in it must change.
    def serialize_name(field, camelize)
      return camelize(field.to_s, camelize) if field.is_a?(Symbol)

      camelize ? camelize_field_set(field.to_s) : field.to_s
    end

    def camelize(name, camelize)
      camelize ? GraphQL::Schema::Member::BuildType.camelize(name) : name
    end

    def camelize_field_set(field_set)
      return field_set if field_set.strip.empty?

      print_selections(parse_selections(field_set))
    end

    def parse_selections(field_set)
      document = GraphQL.parse("{ #{field_set} }")
      definitions = document.definitions
      unless definitions.size == 1 && definitions.first.is_a?(GraphQL::Language::Nodes::OperationDefinition)
        raise ArgumentError, "Invalid field set: #{field_set.inspect}"
      end

      definitions.first.selections
    rescue GraphQL::ParseError => e
      raise ArgumentError, "Invalid field set: #{field_set.inspect} (#{e.message})"
    end

    def print_selections(selections)
      selections.map { |selection| print_selection(selection) }.join(' ')
    end

    def print_selection(selection)
      case selection
      when GraphQL::Language::Nodes::Field
        print_field(selection)
      when GraphQL::Language::Nodes::InlineFragment
        print_inline_fragment(selection)
      else
        raise ArgumentError, "Unsupported selection in field set: #{selection.class}"
      end
    end

    def print_field(field)
      # Names that start with "__" (for example __typename) are introspection names.
      name = field.name.start_with?('__') ? field.name : camelize(field.name, true)
      out = String.new
      out << field.alias << ': ' if field.alias
      out << name
      out << '(' << field.arguments.map { |argument| print_node(argument) }.join(', ') << ')' if field.arguments.any?
      field.directives.each { |directive| out << ' ' << print_node(directive) }
      out << print_nested(field.selections)
      out
    end

    def print_inline_fragment(fragment)
      out = String.new('...')
      out << ' on ' << fragment.type.name if fragment.type
      fragment.directives.each { |directive| out << ' ' << print_node(directive) }
      out << print_nested(fragment.selections)
      out
    end

    def print_nested(selections)
      selections.empty? ? '' : " { #{print_selections(selections)} }"
    end

    # Argument and directive values use the standard printer so that escaping stays correct.
    def print_node(node)
      GraphQL::Language::Printer.new.print(node)
    end
  end
end
