# encoding: BINARY

require 'spec_helper'

describe MQTT::Packet::Connect do
  let(:version) { '5.0' }

  describe 'when creating a MQTT 5 connect packet' do
    subject do
      described_class.new(
        version: version,
        client_id: 'ruby-client',
        clean_session: true,
        keep_alive: 30
      )
    end

    it 'has protocol_name MQTT' do
      expect(subject.protocol_name).to eq('MQTT')
    end

    it 'has protocol_level 0x05' do
      expect(subject.protocol_level).to eq(0x05)
    end

    it 'exposes clean_start as alias for clean_session' do
      expect(subject.clean_start).to eq(true)
      subject.clean_start = false
      expect(subject.clean_session).to eq(false)
    end

    it 'raises on unsupported protocol version' do
      expect { described_class.new(version: '99.0') }.to raise_error(ArgumentError, /Unsupported protocol version/)
    end
  end

  describe 'serialisation (encode_body)' do
    def build_packet(opts = {})
      described_class.new({ version: version, client_id: 'test', keep_alive: 10 }.merge(opts))
    end

    it 'encodes the protocol header correctly' do
      pkt = build_packet
      raw = pkt.to_s
      # Fixed header: type=1, flags=0 → 0x10
      expect(raw.getbyte(0)).to eq(0x10)
    end

    it 'embeds empty properties block (0x00 length) when no properties given' do
      pkt = build_packet
      # Parse it back to verify
      reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: version)
      expect(reparsed.properties).to eq({})
    end

    it 'serialises session_expiry_interval property' do
      pkt = build_packet(properties: { session_expiry_interval: 7200 })
      reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: version)
      expect(reparsed.properties[:session_expiry_interval]).to eq(7200)
    end

    it 'serialises receive_maximum property' do
      pkt = build_packet(properties: { receive_maximum: 50 })
      reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: version)
      expect(reparsed.properties[:receive_maximum]).to eq(50)
    end

    it 'serialises authentication_method and authentication_data' do
      pkt = build_packet(properties: {
        authentication_method: 'SCRAM-SHA-256',
        authentication_data: "\x01\x02".b
      })
      reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: version)
      expect(reparsed.properties[:authentication_method]).to eq('SCRAM-SHA-256')
      expect(reparsed.properties[:authentication_data]).to eq("\x01\x02".b)
    end

    it 'serialises will properties when will is set' do
      pkt = build_packet(
        will_topic: 'last/will',
        will_payload: 'goodbye',
        will_qos: 1,
        will_properties: { will_delay_interval: 60, content_type: 'text/plain' }
      )
      reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: version)
      expect(reparsed.will_topic).to eq('last/will')
      expect(reparsed.will_payload).to eq('goodbye')
      expect(reparsed.will_properties[:will_delay_interval]).to eq(60)
      expect(reparsed.will_properties[:content_type]).to eq('text/plain')
    end

    it 'serialises username and password' do
      pkt = build_packet(username: 'alice', password: 's3cret')
      reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: version)
      expect(reparsed.username).to eq('alice')
      expect(reparsed.password).to eq('s3cret')
    end

    it 'sets clean_start flag (bit 1 of connect_flags)' do
      pkt = build_packet(clean_session: true)
      reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: version)
      expect(reparsed.clean_session).to eq(true)
    end
  end

  describe 'parsing a v3.1.1 packet still works' do
    it 'parses protocol_level 0x04 as version 3.1.1' do
      pkt = described_class.new(version: '3.1.1', client_id: 'old-client', keep_alive: 15)
      reparsed = MQTT::Packet.parse(pkt.to_s.dup)
      expect(reparsed.version).to eq('3.1.1')
      expect(reparsed.protocol_level).to eq(4)
    end
  end
end
