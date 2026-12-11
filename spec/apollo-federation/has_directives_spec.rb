# frozen_string_literal: true

require 'spec_helper'
require 'graphql'
require 'apollo-federation/schema'
require 'apollo-federation/field'
require 'apollo-federation/object'
require 'apollo-federation/interface'
require 'apollo-federation/union'
require 'apollo-federation/enum'
require 'apollo-federation/scalar'
require 'apollo-federation/input_object'

RSpec.describe ApolloFederation::HasDirectives do
  let(:base_schema) do
    Class.new(GraphQL::Schema) do
      include ApolloFederation::Schema
    end
  end

  let(:base_field) do
    Class.new(GraphQL::Schema::Field) do
      include ApolloFederation::Field
    end
  end

  let(:base_object) do
    field_class_for_object = base_field

    Class.new(GraphQL::Schema::Object) do
      include ApolloFederation::Object
      field_class field_class_for_object
    end
  end

  def sdl_for(query_obj, version: '2.3', orphan_types: [])
    types = orphan_types
    schema = Class.new(base_schema) do
      query query_obj
      orphan_types(*types) unless types.empty?
      federation version: version
    end

    schema.execute('{ _service { sdl } }')['data']['_service']['sdl']
  end

  def query_with_field(name, type)
    base = base_object
    Class.new(base) do
      graphql_name 'Query'
      field name, type, null: true
    end
  end

  describe 'object types' do
    {
      'shareable' => ['@federation__shareable', ->(klass) { klass.shareable }],
      'inaccessible' => ['@inaccessible', ->(klass) { klass.inaccessible }],
      'interface_object' => ['@federation__interfaceObject', ->(klass) { klass.interface_object }],
      'tag' => ['@tag(name: "x")', ->(klass) { klass.tag(name: 'x') }],
    }.each do |label, (printed, apply)|
      it "prints #{label} one time when the base class and the subclass both call it" do
        parent = Class.new(base_object) do
          graphql_name 'Parent'
          field :id, String, null: false
        end
        apply.call(parent)
        child = Class.new(parent) do
          graphql_name 'Child'
        end
        apply.call(child)

        declaration = sdl_for(query_with_field(:child, child))[/type Child[^{]*/]

        expect(declaration).to eq("type Child #{printed} ")
      end
    end

    it 'prints extend_type one time when the base class and the subclass both call it (Fed 1)' do
      parent = Class.new(base_object) do
        graphql_name 'Parent'
        extend_type
        field :id, String, null: false
      end
      child = Class.new(parent) do
        graphql_name 'Child'
        extend_type
      end

      declaration = sdl_for(query_with_field(:child, child), version: '1')[/type Child[^{]*/]

      expect(declaration).to eq('type Child @extends ')
    end

    it 'prints both tags when the base class and the subclass use different names' do
      parent = Class.new(base_object) do
        graphql_name 'Parent'
        tag name: 'a'
        field :id, String, null: false
      end
      child = Class.new(parent) do
        graphql_name 'Child'
        tag name: 'b'
      end

      declaration = sdl_for(query_with_field(:child, child))[/type Child[^{]*/]

      expect(declaration).to eq('type Child @tag(name: "b") @tag(name: "a") ')
    end

    it 'prints both keys when the base class and the subclass use different fields' do
      parent = Class.new(base_object) do
        graphql_name 'Parent'
        key fields: :id
        field :id, String, null: false
        field :upc, String, null: false
      end
      child = Class.new(parent) do
        graphql_name 'Child'
        key fields: :upc
      end

      declaration = sdl_for(query_with_field(:child, child))[/type Child[^{]*/]

      expect(declaration).to eq('type Child @federation__key(fields: "upc") @federation__key(fields: "id") ')
    end

    it 'prints one key when the base class and the subclass use the same fields' do
      parent = Class.new(base_object) do
        graphql_name 'Parent'
        key fields: :id
        field :id, String, null: false
      end
      child = Class.new(parent) do
        graphql_name 'Child'
        key fields: :id
      end

      declaration = sdl_for(query_with_field(:child, child))[/type Child[^{]*/]

      expect(declaration).to eq('type Child @federation__key(fields: "id") ')
    end

    it 'keeps own directives first, then inherited directives that are not duplicates' do
      parent = Class.new(base_object) do
        graphql_name 'Parent'
        key fields: :id
        shareable
        inaccessible
        field :id, String, null: false
      end
      child = Class.new(parent) do
        graphql_name 'Child'
        inaccessible
        tag name: 'b'
      end

      expect(child.federation_directives.map { |d| d[:name] }).to eq(%w[inaccessible tag key shareable])
    end

    it 'does not change the directives of the base class' do
      parent = Class.new(base_object) do
        graphql_name 'Parent'
        shareable
      end
      Class.new(parent) { shareable }

      expect(parent.federation_directives).to eq([{ name: 'shareable', arguments: nil }])
    end
  end

  describe 'enums' do
    it 'prints inaccessible and tag one time each, and keeps a tag with another name' do
      parent = Class.new(GraphQL::Schema::Enum) do
        include ApolloFederation::Enum
        graphql_name 'ParentEnum'
        value 'A'
        inaccessible
        tag name: 'x'
        tag name: 'a'
      end
      child = Class.new(parent) do
        graphql_name 'ChildEnum'
        inaccessible
        tag name: 'x'
        tag name: 'b'
      end

      declaration = sdl_for(query_with_field(:thing, child))[/enum ChildEnum[^{]*/]

      expect(declaration).to eq(
        'enum ChildEnum @inaccessible @tag(name: "x") @tag(name: "b") @tag(name: "a") ',
      )
    end
  end

  describe 'unions' do
    it 'prints inaccessible and tag one time each, and keeps a tag with another name' do
      member = Class.new(base_object) do
        graphql_name 'Member'
        field :id, String, null: false
      end
      parent = Class.new(GraphQL::Schema::Union) do
        include ApolloFederation::Union
        graphql_name 'ParentUnion'
        possible_types member
        inaccessible
        tag name: 'x'
        tag name: 'a'
      end
      child = Class.new(parent) do
        graphql_name 'ChildUnion'
        possible_types member
        inaccessible
        tag name: 'x'
        tag name: 'b'
      end

      declaration = sdl_for(query_with_field(:thing, child))[/union ChildUnion[^=]*/]

      expect(declaration).to eq(
        'union ChildUnion @inaccessible @tag(name: "x") @tag(name: "b") @tag(name: "a") ',
      )
    end
  end

  describe 'scalars' do
    it 'prints inaccessible and tag one time each, and keeps a tag with another name' do
      parent = Class.new(GraphQL::Schema::Scalar) do
        include ApolloFederation::Scalar
        graphql_name 'ParentScalar'
        inaccessible
        tag name: 'x'
        tag name: 'a'
      end
      child = Class.new(parent) do
        graphql_name 'ChildScalar'
        inaccessible
        tag name: 'x'
        tag name: 'b'
      end

      sdl = sdl_for(query_with_field(:thing, child))

      expect(sdl).to include(
        'scalar ChildScalar @inaccessible @tag(name: "x") @tag(name: "b") @tag(name: "a")',
      )
    end
  end

  describe 'input objects' do
    it 'prints inaccessible and tag one time each, and keeps a tag with another name' do
      parent = Class.new(GraphQL::Schema::InputObject) do
        include ApolloFederation::InputObject
        graphql_name 'ParentInput'
        argument :id, String, required: false
        inaccessible
        tag name: 'x'
        tag name: 'a'
      end
      child = Class.new(parent) do
        graphql_name 'ChildInput'
        inaccessible
        tag name: 'x'
        tag name: 'b'
      end
      input_type = child
      base = base_object
      query_obj = Class.new(base) do
        graphql_name 'Query'
        field :thing, String, null: true do
          argument :input, input_type, required: false
        end
      end

      declaration = sdl_for(query_obj)[/input ChildInput[^{]*/]

      expect(declaration).to eq(
        'input ChildInput @inaccessible @tag(name: "x") @tag(name: "b") @tag(name: "a") ',
      )
    end
  end

  describe 'interfaces' do
    let(:parent) do
      Module.new do
        include GraphQL::Schema::Interface
        include ApolloFederation::Interface
        graphql_name 'ParentInterface'
        key fields: :id
        tag name: 'a'
        field :id, String, null: false
      end
    end

    let(:child) do
      parent_interface = parent

      Module.new do
        include parent_interface
        graphql_name 'ChildInterface'
      end
    end

    it 'keeps the own directives of the parent interface' do
      expect(parent.federation_directives.map { |d| d[:name] }).to eq(%w[key tag])
    end

    it 'does not give an inherited directive to an interface that includes a keyed interface' do
      expect(child.federation_directives).to eq([])
    end
  end
end
