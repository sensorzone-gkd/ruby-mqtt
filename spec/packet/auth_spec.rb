# encoding: BINARY

require 'spec_helper'

describe MQTT::Packet::Auth do
  let(:version) { '5.0' }

  def round_trip(opts = {})
    pkt = described_class.new({ version: version }.merge(opts))
    raw = pkt.to_s.dup
    MQTT::Packet.parse(raw, version: version)
  end

  it 'has type_id 15' do
    pkt = described_class.new(version: version)
    expect(pkt.type_id).to eq(15)
  end

  it 'raises when created for a non-v5 version' do
    expect { described_class.new(version: '3.1.1') }.to raise_error(ArgumentError, /only valid for MQTT 5/)
  end

  describe 'reason codes' do
    it 'encodes an empty body when reason_code is 0x00 and no properties' do
      pkt = described_class.new(version: version, reason_code: 0x00)
      body = pkt.send(:encode_body)
      expect(body).to eq('')
    end

    it 'round-trips reason_code 0x18 (continue authentication)' do
      reparsed = round_trip(reason_code: 0x18)
      expect(reparsed.reason_code).to eq(0x18)
    end

    it 'round-trips reason_code 0x19 (re-authenticate)' do
      reparsed = round_trip(reason_code: 0x19)
      expect(reparsed.reason_code).to eq(0x19)
    end
  end

  describe 'properties' do
    it 'round-trips authentication_method' do
      reparsed = round_trip(
        reason_code: 0x18,
        properties: { authentication_method: 'SCRAM-SHA-256' }
      )
      expect(reparsed.properties[:authentication_method]).to eq('SCRAM-SHA-256')
    end

    it 'round-trips authentication_data' do
      reparsed = round_trip(
        reason_code: 0x18,
        properties: {
          authentication_method: 'GS2-KRB5',
          authentication_data: "\x01\x02\x03\x04".b
        }
      )
      expect(reparsed.properties[:authentication_data]).to eq("\x01\x02\x03\x04".b)
    end

    it 'round-trips reason_string' do
      reparsed = round_trip(
        reason_code: 0x18,
        properties: { reason_string: 'Provide credentials' }
      )
      expect(reparsed.properties[:reason_string]).to eq('Provide credentials')
    end

    it 'round-trips user_property' do
      reparsed = round_trip(
        reason_code: 0x18,
        properties: { user_property: [['step', '2']] }
      )
      expect(reparsed.properties[:user_property]).to eq([['step', '2']])
    end
  end

  describe 'AUTH packet type in PACKET_TYPES table' do
    it 'is registered at index 15' do
      expect(MQTT::PACKET_TYPES[15]).to eq(MQTT::Packet::Auth)
    end
  end
end
