# encoding: BINARY

require 'spec_helper'

describe MQTT::Packet::Connack do
  let(:version) { '5.0' }

  describe 'when creating a MQTT 5 connack packet' do
    subject { described_class.new(version: version, reason_code: 0x00) }

    it 'reports success? as true for reason_code 0x00' do
      expect(subject.success?).to eq(true)
    end

    it 'reports success? as false for non-zero reason_code' do
      subject.reason_code = 0x87
      expect(subject.success?).to eq(false)
    end

    it 'returns a human-readable return_msg for v5 codes' do
      subject.reason_code = 0x87
      expect(subject.return_msg).to match(/Not authorized/i)
    end

    it 'returns a fallback message for unknown reason codes' do
      subject.reason_code = 0xFE
      expect(subject.return_msg).to match(/0xFE/)
    end
  end

  describe 'round-trip encode/decode' do
    def round_trip(opts = {})
      pkt = described_class.new({ version: version, reason_code: 0x00 }.merge(opts))
      raw = pkt.to_s.dup
      MQTT::Packet.parse(raw, version: version)
    end

    it 'encodes and decodes reason_code 0x00 (success)' do
      reparsed = round_trip(reason_code: 0x00)
      expect(reparsed.reason_code).to eq(0x00)
      expect(reparsed.success?).to eq(true)
    end

    it 'encodes and decodes reason_code 0x87 (not authorized)' do
      reparsed = round_trip(reason_code: 0x87)
      expect(reparsed.reason_code).to eq(0x87)
      expect(reparsed.success?).to eq(false)
    end

    it 'encodes and decodes session_present flag' do
      reparsed = round_trip(session_present: true)
      expect(reparsed.session_present).to eq(true)
    end

    it 'encodes and decodes properties' do
      reparsed = round_trip(
        reason_code: 0x00,
        properties: {
          receive_maximum: 100,
          topic_alias_maximum: 10,
          assigned_client_identifier: 'server-assigned-id',
          retain_available: 1,
          maximum_qos: 1
        }
      )
      expect(reparsed.properties[:receive_maximum]).to eq(100)
      expect(reparsed.properties[:topic_alias_maximum]).to eq(10)
      expect(reparsed.properties[:assigned_client_identifier]).to eq('server-assigned-id')
      expect(reparsed.properties[:retain_available]).to eq(1)
      expect(reparsed.properties[:maximum_qos]).to eq(1)
    end

    it 'encodes and decodes reason_string in properties' do
      reparsed = round_trip(
        reason_code: 0x87,
        properties: { reason_string: 'Subscription not authorized' }
      )
      expect(reparsed.properties[:reason_string]).to eq('Subscription not authorized')
    end
  end

  describe 'backward compatibility with v3.1.1' do
    it 'parses a v3.1.1 connack with return_code' do
      pkt = described_class.new(version: '3.1.1', return_code: 0x00)
      reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '3.1.1')
      expect(reparsed.return_code).to eq(0x00)
      expect(reparsed.success?).to eq(true)
    end

    it 'reports v3.1.1 return_msg correctly' do
      pkt = described_class.new(version: '3.1.1', return_code: 0x05)
      pkt.version = '3.1.1'
      expect(pkt.return_msg).to match(/not authorised/i)
    end
  end
end
