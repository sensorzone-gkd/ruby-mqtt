# encoding: BINARY

require 'spec_helper'

describe MQTT::Packet::Publish do
  let(:version) { '5.0' }

  describe 'round-trip encode/decode (MQTT 5)' do
    def round_trip(opts = {})
      defaults = { version: version, topic: 'test/topic', payload: 'hello', qos: 0, id: 0 }
      pkt = described_class.new(defaults.merge(opts))
      raw = pkt.to_s.dup
      MQTT::Packet.parse(raw, version: version)
    end

    it 'encodes and decodes a basic publish without properties' do
      reparsed = round_trip
      expect(reparsed.topic).to eq('test/topic')
      expect(reparsed.payload).to eq('hello')
      expect(reparsed.properties).to eq({})
    end

    it 'encodes and decodes payload_format_indicator' do
      reparsed = round_trip(properties: { payload_format_indicator: 1 })
      expect(reparsed.properties[:payload_format_indicator]).to eq(1)
    end

    it 'encodes and decodes message_expiry_interval' do
      reparsed = round_trip(properties: { message_expiry_interval: 60 })
      expect(reparsed.properties[:message_expiry_interval]).to eq(60)
    end

    it 'encodes and decodes content_type' do
      reparsed = round_trip(properties: { content_type: 'application/json' })
      expect(reparsed.properties[:content_type]).to eq('application/json')
    end

    it 'encodes and decodes response_topic' do
      reparsed = round_trip(properties: { response_topic: 'replies/42' })
      expect(reparsed.properties[:response_topic]).to eq('replies/42')
    end

    it 'encodes and decodes correlation_data' do
      data = "\xCA\xFE".b
      reparsed = round_trip(properties: { correlation_data: data })
      expect(reparsed.properties[:correlation_data]).to eq(data)
    end

    it 'encodes and decodes topic_alias' do
      reparsed = round_trip(properties: { topic_alias: 3 })
      expect(reparsed.properties[:topic_alias]).to eq(3)
    end

    it 'encodes and decodes user_property' do
      reparsed = round_trip(properties: { user_property: [['x-trace', 'abc123']] })
      expect(reparsed.properties[:user_property]).to eq([['x-trace', 'abc123']])
    end

    it 'encodes and decodes subscription_identifier' do
      reparsed = round_trip(properties: { subscription_identifier: 5 })
      expect(reparsed.properties[:subscription_identifier]).to eq(5)
    end

    it 'encodes and decodes publish with QoS 1 (includes packet_id)' do
      reparsed = round_trip(
        qos: 1,
        id: 42,
        properties: { message_expiry_interval: 300 }
      )
      expect(reparsed.qos).to eq(1)
      expect(reparsed.id).to eq(42)
      expect(reparsed.properties[:message_expiry_interval]).to eq(300)
    end

    it 'handles a binary payload with properties' do
      binary_payload = (0..255).map(&:chr).join.b
      reparsed = round_trip(payload: binary_payload, properties: { payload_format_indicator: 0 })
      expect(reparsed.payload).to eq(binary_payload)
    end
  end

  describe 'backward compatibility with MQTT 3.1.1' do
    it 'encodes a publish without properties block for v3.1.1' do
      pkt = described_class.new(version: '3.1.1', topic: 'a/b', payload: 'msg')
      reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '3.1.1')
      expect(reparsed.topic).to eq('a/b')
      expect(reparsed.payload).to eq('msg')
    end
  end
end
