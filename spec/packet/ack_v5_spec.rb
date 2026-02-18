# encoding: BINARY

require 'spec_helper'

shared_examples 'an MQTT 5 ACK packet' do |packet_class|
  let(:version) { '5.0' }

  def round_trip(opts = {})
    pkt = packet_class.new({ version: version, id: 1 }.merge(opts))
    raw = pkt.to_s.dup
    MQTT::Packet.parse(raw, version: version)
  end

  it 'omits reason_code and properties when reason_code is 0x00 and properties empty' do
    pkt = packet_class.new(version: version, id: 10)
    # Body should be just the 2-byte packet_id
    body = pkt.send(:encode_body)
    expect(body.bytesize).to eq(2)
  end

  it 'round-trips with reason_code 0x00' do
    reparsed = round_trip(reason_code: 0x00)
    expect(reparsed.id).to eq(1)
    expect(reparsed.reason_code).to eq(0x00)
  end

  it 'round-trips with a non-zero reason_code' do
    reparsed = round_trip(reason_code: 0x80)
    expect(reparsed.reason_code).to eq(0x80)
  end

  it 'round-trips with reason_code and reason_string property' do
    reparsed = round_trip(
      reason_code: 0x83,
      properties: { reason_string: 'implementation error' }
    )
    expect(reparsed.reason_code).to eq(0x83)
    expect(reparsed.properties[:reason_string]).to eq('implementation error')
  end

  it 'round-trips with user_property' do
    reparsed = round_trip(
      reason_code: 0x00,
      properties: { user_property: [['debug', 'true']] }
    )
    expect(reparsed.properties[:user_property]).to eq([['debug', 'true']])
  end

  describe 'backward compatibility with MQTT 3.1.1' do
    it 'encodes just the packet_id for v3.1.1' do
      pkt = packet_class.new(version: '3.1.1', id: 5)
      body = pkt.send(:encode_body)
      expect(body.bytesize).to eq(2)
    end

    it 'raises on extra bytes in v3.1.1 body' do
      pkt = packet_class.new(version: '3.1.1', id: 5)
      raw = pkt.to_s.dup
      # Manually append extra bytes to the body
      raw_with_extra = raw[0..0] + [(raw[1].ord + 1)].pack('C') + raw[2..-1] + "\xFF"
      expect { MQTT::Packet.parse(raw_with_extra, version: '3.1.1') }.to raise_error(MQTT::ProtocolException)
    end
  end
end

describe MQTT::Packet::Puback do
  it_behaves_like 'an MQTT 5 ACK packet', MQTT::Packet::Puback
end

describe MQTT::Packet::Pubrec do
  it_behaves_like 'an MQTT 5 ACK packet', MQTT::Packet::Pubrec
end

describe MQTT::Packet::Pubrel do
  let(:version) { '5.0' }

  it 'round-trips with reason_code' do
    pkt = MQTT::Packet::Pubrel.new(version: version, id: 7, reason_code: 0x92)
    raw = pkt.to_s.dup
    reparsed = MQTT::Packet.parse(raw, version: version)
    expect(reparsed.reason_code).to eq(0x92)
  end

  it 'validates PUBREL flags (bit 1 must be set)' do
    pkt = MQTT::Packet::Pubrel.new(version: version, id: 1)
    expect(pkt.flags).to eq([false, true, false, false])
  end
end

describe MQTT::Packet::Pubcomp do
  it_behaves_like 'an MQTT 5 ACK packet', MQTT::Packet::Pubcomp
end
