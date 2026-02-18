# encoding: BINARY

require 'spec_helper'

describe MQTT::Packet::Suback do
  let(:version) { '5.0' }

  def round_trip(opts = {})
    pkt = described_class.new({ version: version, id: 1, return_codes: [0x00] }.merge(opts))
    raw = pkt.to_s.dup
    MQTT::Packet.parse(raw, version: version)
  end

  describe 'MQTT 5 reason codes' do
    it 'round-trips granted QoS 0' do
      reparsed = round_trip(return_codes: [0x00])
      expect(reparsed.return_codes).to eq([0x00])
    end

    it 'round-trips granted QoS 1' do
      reparsed = round_trip(return_codes: [0x01])
      expect(reparsed.return_codes).to eq([0x01])
    end

    it 'round-trips granted QoS 2' do
      reparsed = round_trip(return_codes: [0x02])
      expect(reparsed.return_codes).to eq([0x02])
    end

    it 'round-trips error reason code 0x80 (unspecified error)' do
      reparsed = round_trip(return_codes: [0x80])
      expect(reparsed.return_codes).to eq([0x80])
    end

    it 'round-trips multiple return_codes' do
      reparsed = round_trip(return_codes: [0x01, 0x02, 0x80])
      expect(reparsed.return_codes).to eq([0x01, 0x02, 0x80])
    end
  end

  describe 'properties' do
    it 'encodes and decodes reason_string' do
      reparsed = round_trip(
        return_codes: [0x80],
        properties: { reason_string: 'Topic not allowed' }
      )
      expect(reparsed.properties[:reason_string]).to eq('Topic not allowed')
    end

    it 'encodes and decodes user_property' do
      reparsed = round_trip(properties: { user_property: [['k', 'v']] })
      expect(reparsed.properties[:user_property]).to eq([['k', 'v']])
    end
  end

  describe 'backward compatibility with MQTT 3.1.1' do
    it 'encodes and decodes return_codes without properties block' do
      pkt = described_class.new(version: '3.1.1', id: 1, return_codes: [0, 1, 2])
      raw = pkt.to_s.dup
      reparsed = MQTT::Packet.parse(raw, version: '3.1.1')
      expect(reparsed.return_codes).to eq([0, 1, 2])
    end
  end
end
