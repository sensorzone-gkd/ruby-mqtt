# encoding: BINARY

require 'spec_helper'

describe MQTT::Packet::Subscribe do
  let(:version) { '5.0' }

  def round_trip(topics, opts = {})
    pkt = described_class.new({ version: version, id: 1, topics: topics }.merge(opts))
    raw = pkt.to_s.dup
    MQTT::Packet.parse(raw, version: version)
  end

  describe 'subscription options byte (MQTT 5)' do
    it 'encodes QoS in bits 0-1' do
      pkt = described_class.new(version: version, id: 1, topics: { 'a/b' => { qos: 2 } })
      raw = pkt.to_s.dup
      reparsed = MQTT::Packet.parse(raw, version: version)
      expect(reparsed.topics[0][1][:qos]).to eq(2)
    end

    it 'encodes no_local flag (bit 2)' do
      pkt = described_class.new(version: version, id: 1, topics: { 'a/b' => { qos: 1, no_local: true } })
      raw = pkt.to_s.dup
      reparsed = MQTT::Packet.parse(raw, version: version)
      expect(reparsed.topics[0][1][:no_local]).to eq(true)
    end

    it 'encodes retain_as_published flag (bit 3)' do
      pkt = described_class.new(version: version, id: 1, topics: { 'a/b' => { qos: 0, retain_as_published: true } })
      raw = pkt.to_s.dup
      reparsed = MQTT::Packet.parse(raw, version: version)
      expect(reparsed.topics[0][1][:retain_as_published]).to eq(true)
    end

    it 'encodes retain_handling in bits 4-5' do
      pkt = described_class.new(version: version, id: 1, topics: { 'a/b' => { qos: 1, retain_handling: 2 } })
      raw = pkt.to_s.dup
      reparsed = MQTT::Packet.parse(raw, version: version)
      expect(reparsed.topics[0][1][:retain_handling]).to eq(2)
    end

    it 'handles a full set of options' do
      opts = { qos: 1, no_local: true, retain_as_published: true, retain_handling: 1 }
      reparsed = round_trip({ 'sensor/+' => opts })
      expect(reparsed.topics[0][0]).to eq('sensor/+')
      opts.each do |k, v|
        expect(reparsed.topics[0][1][k]).to eq(v)
      end
    end
  end

  describe 'properties' do
    it 'encodes and decodes subscription_identifier' do
      reparsed = round_trip({ 'a/b' => 0 }, properties: { subscription_identifier: 3 })
      expect(reparsed.properties[:subscription_identifier]).to eq(3)
    end

    it 'encodes and decodes user_property' do
      reparsed = round_trip({ 'a/b' => 0 }, properties: { user_property: [['src', 'app']] })
      expect(reparsed.properties[:user_property]).to eq([['src', 'app']])
    end
  end

  describe 'multiple topics' do
    it 'encodes and decodes multiple topics with mixed options' do
      topics = {
        'sensor/temp' => { qos: 1, no_local: false },
        'sensor/hum' => { qos: 2, no_local: true }
      }
      reparsed = round_trip(topics)
      expect(reparsed.topics.map(&:first)).to include('sensor/temp', 'sensor/hum')
    end
  end

  describe 'backward compatibility with MQTT 3.1.1' do
    it 'accepts integer QoS values in v3.1.1 mode' do
      pkt = described_class.new(version: '3.1.1', id: 1, topics: { 'a/b' => 1 })
      raw = pkt.to_s.dup
      reparsed = MQTT::Packet.parse(raw, version: '3.1.1')
      expect(reparsed.topics[0]).to eq(['a/b', 1])
    end
  end
end
