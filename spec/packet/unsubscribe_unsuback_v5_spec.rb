# encoding: BINARY

require 'spec_helper'

describe MQTT::Packet::Unsubscribe do
  let(:version) { '5.0' }

  def round_trip(topics, opts = {})
    pkt = described_class.new({ version: version, id: 1, topics: topics }.merge(opts))
    raw = pkt.to_s.dup
    MQTT::Packet.parse(raw, version: version)
  end

  it 'round-trips topics without properties' do
    reparsed = round_trip(['a/b', 'c/d'])
    expect(reparsed.topics).to eq(['a/b', 'c/d'])
  end

  it 'encodes and decodes user_property' do
    reparsed = round_trip(['a/b'], properties: { user_property: [['reason', 'cleanup']] })
    expect(reparsed.properties[:user_property]).to eq([['reason', 'cleanup']])
  end

  describe 'backward compatibility with MQTT 3.1.1' do
    it 'encodes and decodes topics without properties block' do
      pkt = described_class.new(version: '3.1.1', id: 1, topics: ['x/y'])
      raw = pkt.to_s.dup
      reparsed = MQTT::Packet.parse(raw, version: '3.1.1')
      expect(reparsed.topics).to eq(['x/y'])
    end
  end
end

describe MQTT::Packet::Unsuback do
  let(:version) { '5.0' }

  def round_trip(opts = {})
    pkt = described_class.new({ version: version, id: 1 }.merge(opts))
    raw = pkt.to_s.dup
    MQTT::Packet.parse(raw, version: version)
  end

  describe 'MQTT 5' do
    it 'round-trips with reason_codes' do
      reparsed = round_trip(reason_codes: [0x00, 0x11])
      expect(reparsed.reason_codes).to eq([0x00, 0x11])
    end

    it 'round-trips with reason_string property' do
      reparsed = round_trip(
        reason_codes: [0x00],
        properties: { reason_string: 'OK' }
      )
      expect(reparsed.properties[:reason_string]).to eq('OK')
    end

    it 'round-trips with user_property' do
      reparsed = round_trip(
        reason_codes: [0x00],
        properties: { user_property: [['trace', 'xyz']] }
      )
      expect(reparsed.properties[:user_property]).to eq([['trace', 'xyz']])
    end
  end

  describe 'backward compatibility with MQTT 3.1.1' do
    it 'encodes just the packet_id for v3.1.1' do
      pkt = described_class.new(version: '3.1.1', id: 5)
      raw = pkt.to_s.dup
      reparsed = MQTT::Packet.parse(raw, version: '3.1.1')
      expect(reparsed.id).to eq(5)
    end
  end
end
