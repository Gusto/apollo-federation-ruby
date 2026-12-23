# frozen_string_literal: true

require 'spec_helper'
require 'apollo-federation/field_set_serializer'

RSpec.describe ApolloFederation::FieldSetSerializer do
  context 'when camelize is true' do
    let(:camelize) { true }

    it 'serializes symbols' do
      expect(
        described_class.serialize(:id, camelize: camelize),
      ).to eql('id')
    end

    it 'serializes snake case symbols as lower camelcase' do
      expect(
        described_class.serialize(:product_id, camelize: camelize),
      ).to eql('productId')
    end

    it 'serializes arrays of symbols' do
      expect(
        described_class.serialize(%i[qualifier id], camelize: camelize),
      ).to eql('qualifier id')
    end

    it 'serializes nested selections' do
      expect(
        described_class.serialize([:id, organization: :id], camelize: camelize),
      ).to eql('id organization { id }')
    end

    it 'serializes strings' do
      expect(
        described_class.serialize('product_id', camelize: camelize),
      ).to eql('productId')
    end

    it 'does not change enum argument values' do
      expect(
        described_class.serialize('weight(unit: KILO_GRAMS)', camelize: camelize),
      ).to eql('weight(unit: KILO_GRAMS)')
    end

    it 'does not change argument names' do
      expect(
        described_class.serialize('shipping_estimate(zip_code: "a_b")', camelize: camelize),
      ).to eql('shippingEstimate(zip_code: "a_b")')
    end

    it 'does not change type conditions' do
      expect(
        described_class.serialize('... on Book { page_count }', camelize: camelize),
      ).to eql('... on Book { pageCount }')
    end

    it 'does not change __typename' do
      expect(
        described_class.serialize('__typename id', camelize: camelize),
      ).to eql('__typename id')
    end

    it 'does not change aliases' do
      expect(
        described_class.serialize('alias_name: field_name', camelize: camelize),
      ).to eql('alias_name: fieldName')
    end

    it 'camelizes nested field names in strings' do
      expect(
        described_class.serialize('id org_unit { unit_id }', camelize: camelize),
      ).to eql('id orgUnit { unitId }')
    end

    it 'serializes hash keys with arguments' do
      fields = { 'dims(unit: CM)' => :total_size }

      expect(
        described_class.serialize(fields, camelize: camelize),
      ).to eql('dims(unit: CM) { totalSize }')
    end

    it 'does not change string arguments' do
      expect(
        described_class.serialize('f(text: "a  b\\nc")', camelize: camelize),
      ).to eql('f(text: "a  b\\nc")')
    end

    it 'returns an empty string unchanged' do
      expect(
        described_class.serialize('', camelize: camelize),
      ).to eql('')
    end

    it 'raises ArgumentError for an invalid string' do
      expect do
        described_class.serialize('id {', camelize: camelize)
      end.to raise_error(ArgumentError, /id \{/)
    end

    it 'raises ArgumentError for a named fragment spread' do
      expect do
        described_class.serialize('...Frag', camelize: camelize)
      end.to raise_error(ArgumentError)
    end
  end

  context 'when camelize is false' do
    let(:camelize) { false }

    it 'serializes symbols' do
      expect(
        described_class.serialize(:id, camelize: camelize),
      ).to eql('id')
    end

    it 'serializes snake case symbols without modification' do
      expect(
        described_class.serialize(:product_id, camelize: camelize),
      ).to eql('product_id')
    end

    it 'serializes arrays of symbols' do
      expect(
        described_class.serialize(%i[qualifier_id id], camelize: camelize),
      ).to eql('qualifier_id id')
    end

    it 'serializes nested selections' do
      expect(
        described_class.serialize([:id, organization: :id], camelize: camelize),
      ).to eql('id organization { id }')
    end

    it 'serializes strings without modification' do
      expect(
        described_class.serialize('product_id', camelize: camelize),
      ).to eql('product_id')
    end

    it 'does not change strings with arguments' do
      expect(
        described_class.serialize('weight(unit: KILO_GRAMS)', camelize: camelize),
      ).to eql('weight(unit: KILO_GRAMS)')
    end

    it 'does not change field names in strings' do
      expect(
        described_class.serialize('... on Book { page_count }', camelize: camelize),
      ).to eql('... on Book { page_count }')
    end

    it 'does not change __typename' do
      expect(
        described_class.serialize('__typename id', camelize: camelize),
      ).to eql('__typename id')
    end

    it 'does not change aliases' do
      expect(
        described_class.serialize('alias_name: field_name', camelize: camelize),
      ).to eql('alias_name: field_name')
    end

    it 'does not change hash keys with arguments' do
      fields = { 'dims(unit: CM)' => :total_size }

      expect(
        described_class.serialize(fields, camelize: camelize),
      ).to eql('dims(unit: CM) { total_size }')
    end

    it 'does not change string arguments' do
      expect(
        described_class.serialize('f(text: "a  b\\nc")', camelize: camelize),
      ).to eql('f(text: "a  b\\nc")')
    end

    it 'returns an empty string unchanged' do
      expect(
        described_class.serialize('', camelize: camelize),
      ).to eql('')
    end
  end
end
