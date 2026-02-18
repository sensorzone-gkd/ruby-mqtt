# encoding: BINARY

require 'spec_helper'

describe MQTT::Packet::Disconnect do
  let(:version) { '5.0' }

  def round_trip(opts = {})
    pkt = described_class.new({ version: version }.merge(opts))
    raw = pkt.to_s.dup
    MQTT::Packet.parse(raw, version: version)
  end

  describe 'MQTT 5 disconnect' do
    it 'encodes an empty body when reason_code is 0x00 and no properties' do
      pkt = described_class.new(version: version, reason_code: 0x00)
      body = pkt.send(:encode_body)
      expect(body).to eq('')
    end

    it 'round-trips with reason_code 0x00 (normal disconnection)' do
      reparsed = round_trip(reason_code: 0x00)
      expect(reparsed.reason_code).to eq(0x00)
    end

    it 'round-trips with reason_code 0x04 (disconnect with will message)' do
      reparsed = round_trip(reason_code: 0x04)
      expect(reparsed.reason_code).to eq(0x04)
    end

    it 'round-trips with reason_code 0x80 (unspecified error)' do
      reparsed = round_trip(reason_code: 0x80)
      expect(reparsed.reason_code).to eq(0x80)
    end

    it 'round-trips with session_expiry_interval property' do
      reparsed = round_trip(
        reason_code: 0x00,
        properties: { session_expiry_interval: 3600 }
      )
      expect(reparsed.properties[:session_expiry_interval]).to eq(3600)
    end

    it 'round-trips with reason_string property' do
      reparsed = round_trip(
        reason_code: 0x8B,
        properties: { reason_string: 'Server shutting down for maintenance' }
      )
      expect(reparsed.reason_code).to eq(0x8B)
      expect(reparsed.properties[:reason_string]).to eq('Server shutting down for maintenance')
    end

    it 'round-trips with server_reference property' do
      reparsed = round_trip(
        reason_code: 0x9C,
        properties: { server_reference: 'broker2.example.com:1883' }
      )
      expect(reparsed.properties[:server_reference]).to eq('broker2.example.com:1883')
    end
  end

  describe 'backward compatibility with MQTT 3.1.1' do
    it 'encodes an empty body for v3.1.1' do
      pkt = described_class.new(version: '3.1.1')
      expect(pkt.to_s.bytesize).to eq(2)
    end

    it 'raises on extra bytes in v3.1.1 body' do
      raw = "\xE0\x01\x00"
      expect { MQTT::Packet.parse(raw.b.dup, version: '3.1.1') }.to raise_error(MQTT::ProtocolException)
    end
  end
end
