# encoding: BINARY

require 'spec_helper'

describe MQTT::Packet::Properties do
  subject { described_class }

  # ---- Variable byte integer ----

  describe '.encode_variable_byte_int' do
    {
      0          => "\x00",
      127        => "\x7F",
      128        => "\x80\x01",
      16383      => "\xFF\x7F",
      16384      => "\x80\x80\x01",
      2097151    => "\xFF\xFF\x7F",
      2097152    => "\x80\x80\x80\x01",
      268435455  => "\xFF\xFF\xFF\x7F"
    }.each do |value, expected|
      it "encodes #{value} correctly" do
        result = subject.encode_variable_byte_int(value)
        expect(result).to eq(expected.b)
      end
    end

    it 'raises when value is too large' do
      expect { subject.encode_variable_byte_int(268_435_456) }.to raise_error(ArgumentError)
    end
  end

  describe '.decode_variable_byte_int' do
    {
      "\x00"               => [0, 1],
      "\x7F"               => [127, 1],
      "\x80\x01"           => [128, 2],
      "\xFF\x7F"           => [16383, 2],
      "\x80\x80\x01"       => [16384, 3],
      "\xFF\xFF\xFF\x7F"   => [268435455, 4]
    }.each do |bytes, (expected_value, expected_consumed)|
      it "decodes #{bytes.inspect} to #{expected_value}" do
        value, consumed = subject.decode_variable_byte_int(bytes.b)
        expect(value).to eq(expected_value)
        expect(consumed).to eq(expected_consumed)
      end
    end

    it 'raises on malformed input (empty)' do
      expect { subject.decode_variable_byte_int(''.b) }.to raise_error(MQTT::ProtocolException)
    end
  end

  # ---- Round-trip encode/decode for each property type ----

  describe 'encode/decode round-trips' do
    def round_trip(props)
      encoded = subject.encode(props)
      buf = encoded.b.dup
      subject.decode(buf)
    end

    it 'handles empty properties' do
      encoded = subject.encode({})
      expect(encoded).to eq("\x00".b)
      result = subject.decode("\x00".b.dup)
      expect(result).to eq({})
    end

    it 'encodes and decodes payload_format_indicator (byte)' do
      result = round_trip(payload_format_indicator: 1)
      expect(result[:payload_format_indicator]).to eq(1)
    end

    it 'encodes and decodes message_expiry_interval (four byte int)' do
      result = round_trip(message_expiry_interval: 86400)
      expect(result[:message_expiry_interval]).to eq(86400)
    end

    it 'encodes and decodes content_type (utf8 string)' do
      result = round_trip(content_type: 'application/json')
      expect(result[:content_type]).to eq('application/json')
    end

    it 'encodes and decodes response_topic (utf8 string)' do
      result = round_trip(response_topic: 'replies/request-1')
      expect(result[:response_topic]).to eq('replies/request-1')
    end

    it 'encodes and decodes correlation_data (binary data)' do
      result = round_trip(correlation_data: "\x01\x02\x03".b)
      expect(result[:correlation_data]).to eq("\x01\x02\x03".b)
    end

    it 'encodes and decodes subscription_identifier (variable byte int)' do
      result = round_trip(subscription_identifier: 42)
      expect(result[:subscription_identifier]).to eq(42)
    end

    it 'encodes and decodes multiple subscription_identifiers' do
      result = round_trip(subscription_identifier: [1, 2, 3])
      expect(result[:subscription_identifier]).to eq([1, 2, 3])
    end

    it 'encodes and decodes session_expiry_interval (four byte int)' do
      result = round_trip(session_expiry_interval: 3600)
      expect(result[:session_expiry_interval]).to eq(3600)
    end

    it 'encodes and decodes session_expiry_interval max value (0xFFFFFFFF)' do
      result = round_trip(session_expiry_interval: 0xFFFFFFFF)
      expect(result[:session_expiry_interval]).to eq(0xFFFFFFFF)
    end

    it 'encodes and decodes assigned_client_identifier (utf8 string)' do
      result = round_trip(assigned_client_identifier: 'auto-generated-id')
      expect(result[:assigned_client_identifier]).to eq('auto-generated-id')
    end

    it 'encodes and decodes server_keep_alive (two byte int)' do
      result = round_trip(server_keep_alive: 60)
      expect(result[:server_keep_alive]).to eq(60)
    end

    it 'encodes and decodes authentication_method (utf8 string)' do
      result = round_trip(authentication_method: 'SCRAM-SHA-256')
      expect(result[:authentication_method]).to eq('SCRAM-SHA-256')
    end

    it 'encodes and decodes authentication_data (binary data)' do
      result = round_trip(authentication_data: "\xDE\xAD\xBE\xEF".b)
      expect(result[:authentication_data]).to eq("\xDE\xAD\xBE\xEF".b)
    end

    it 'encodes and decodes request_problem_information (byte)' do
      result = round_trip(request_problem_information: 1)
      expect(result[:request_problem_information]).to eq(1)
    end

    it 'encodes and decodes will_delay_interval (four byte int)' do
      result = round_trip(will_delay_interval: 30)
      expect(result[:will_delay_interval]).to eq(30)
    end

    it 'encodes and decodes request_response_information (byte)' do
      result = round_trip(request_response_information: 1)
      expect(result[:request_response_information]).to eq(1)
    end

    it 'encodes and decodes response_information (utf8 string)' do
      result = round_trip(response_information: '/responses')
      expect(result[:response_information]).to eq('/responses')
    end

    it 'encodes and decodes server_reference (utf8 string)' do
      result = round_trip(server_reference: 'broker2.example.com:1883')
      expect(result[:server_reference]).to eq('broker2.example.com:1883')
    end

    it 'encodes and decodes reason_string (utf8 string)' do
      result = round_trip(reason_string: 'Normal disconnection')
      expect(result[:reason_string]).to eq('Normal disconnection')
    end

    it 'encodes and decodes receive_maximum (two byte int)' do
      result = round_trip(receive_maximum: 100)
      expect(result[:receive_maximum]).to eq(100)
    end

    it 'encodes and decodes topic_alias_maximum (two byte int)' do
      result = round_trip(topic_alias_maximum: 10)
      expect(result[:topic_alias_maximum]).to eq(10)
    end

    it 'encodes and decodes topic_alias (two byte int)' do
      result = round_trip(topic_alias: 5)
      expect(result[:topic_alias]).to eq(5)
    end

    it 'encodes and decodes maximum_qos (byte)' do
      result = round_trip(maximum_qos: 1)
      expect(result[:maximum_qos]).to eq(1)
    end

    it 'encodes and decodes retain_available (byte)' do
      result = round_trip(retain_available: 1)
      expect(result[:retain_available]).to eq(1)
    end

    it 'encodes and decodes a single user_property pair' do
      result = round_trip(user_property: [['key', 'value']])
      expect(result[:user_property]).to eq([['key', 'value']])
    end

    it 'encodes and decodes multiple user_property pairs' do
      pairs = [['x-trace-id', '123'], ['x-source', 'app']]
      result = round_trip(user_property: pairs)
      expect(result[:user_property]).to eq(pairs)
    end

    it 'encodes and decodes maximum_packet_size (four byte int)' do
      result = round_trip(maximum_packet_size: 65536)
      expect(result[:maximum_packet_size]).to eq(65536)
    end

    it 'encodes and decodes wildcard_subscription_available (byte)' do
      result = round_trip(wildcard_subscription_available: 1)
      expect(result[:wildcard_subscription_available]).to eq(1)
    end

    it 'encodes and decodes subscription_identifiers_available (byte)' do
      result = round_trip(subscription_identifiers_available: 0)
      expect(result[:subscription_identifiers_available]).to eq(0)
    end

    it 'encodes and decodes shared_subscription_available (byte)' do
      result = round_trip(shared_subscription_available: 1)
      expect(result[:shared_subscription_available]).to eq(1)
    end

    it 'handles multiple properties together in a round-trip' do
      props = {
        session_expiry_interval: 3600,
        receive_maximum: 50,
        topic_alias_maximum: 10,
        user_property: [['env', 'prod'], ['ver', '2']],
        reason_string: 'all good'
      }
      result = round_trip(props)
      expect(result[:session_expiry_interval]).to eq(3600)
      expect(result[:receive_maximum]).to eq(50)
      expect(result[:topic_alias_maximum]).to eq(10)
      expect(result[:user_property]).to eq([['env', 'prod'], ['ver', '2']])
      expect(result[:reason_string]).to eq('all good')
    end

    it 'raises on unknown property name' do
      expect { subject.encode(unknown_prop: 42) }.to raise_error(ArgumentError, /Unknown property/)
    end
  end
end
