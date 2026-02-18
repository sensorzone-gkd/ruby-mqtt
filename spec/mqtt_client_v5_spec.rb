# encoding: BINARY

require 'spec_helper'

describe MQTT::Client do
  let(:version) { '5.0' }

  # Build a minimal CONNACK binary (success, no properties)
  def connack_bytes(reason_code: 0x00, session_present: false, properties: {})
    pkt = MQTT::Packet::Connack.new(
      version: '5.0',
      reason_code: reason_code,
      session_present: session_present,
      properties: properties
    )
    pkt.to_s
  end

  # Build a mock socket that returns canned data and records writes
  def mock_socket(read_data)
    socket = StringIO.new(read_data.b)
    socket.set_encoding('binary') if socket.respond_to?(:set_encoding)
    allow(socket).to receive(:closed?).and_return(false)
    allow(socket).to receive(:close)
    socket
  end

  let(:client) do
    MQTT::Client.new(
      host: 'localhost',
      version: version,
      client_id: 'ruby-v5-test',
      keep_alive: 10
    )
  end

  describe 'client initialisation' do
    it 'defaults to MQTT 3.1.1' do
      c = MQTT::Client.new(host: 'localhost')
      expect(c.version).to eq('3.1.1')
      expect(c.v5?).to eq(false)
    end

    it 'supports version 5.0' do
      expect(client.version).to eq('5.0')
      expect(client.v5?).to eq(true)
    end

    it 'exposes MQTT 5 specific attributes with defaults' do
      expect(client.session_expiry_interval).to eq(0)
      expect(client.receive_maximum).to eq(65535)
      expect(client.topic_alias_maximum).to eq(0)
      expect(client.request_response_information).to eq(false)
      expect(client.request_problem_information).to eq(true)
    end

    it 'exposes clean_start as alias for clean_session' do
      client.clean_start = false
      expect(client.clean_session).to eq(false)
    end
  end

  describe '#connect' do
    let(:socket) { mock_socket(connack_bytes) }

    before do
      allow(TCPSocket).to receive(:new).and_return(socket)
    end

    it 'sends a CONNECT packet with protocol_level 0x05' do
      written = ''
      allow(socket).to receive(:write) { |data| written += data }
      client.connect
      connect_pkt = MQTT::Packet.parse(written.b.dup, version: version)
      expect(connect_pkt).to be_a(MQTT::Packet::Connect)
      expect(connect_pkt.protocol_level).to eq(0x05)
    end

    it 'includes session_expiry_interval in CONNECT properties when set' do
      client.session_expiry_interval = 3600
      written = ''
      allow(socket).to receive(:write) { |data| written += data }
      client.connect
      connect_pkt = MQTT::Packet.parse(written.b.dup, version: version)
      expect(connect_pkt.properties[:session_expiry_interval]).to eq(3600)
    end

    it 'includes receive_maximum in CONNECT properties when non-default' do
      client.receive_maximum = 50
      written = ''
      allow(socket).to receive(:write) { |data| written += data }
      client.connect
      connect_pkt = MQTT::Packet.parse(written.b.dup, version: version)
      expect(connect_pkt.properties[:receive_maximum]).to eq(50)
    end

    it 'includes authentication_method in CONNECT properties when set' do
      client.authentication_method = 'PLAIN'
      client.authentication_data = "\x00user\x00pass"
      written = ''
      allow(socket).to receive(:write) { |data| written += data }
      client.connect
      connect_pkt = MQTT::Packet.parse(written.b.dup, version: version)
      expect(connect_pkt.properties[:authentication_method]).to eq('PLAIN')
    end

    it 'applies server receive_maximum from CONNACK properties' do
      conn_bytes = connack_bytes(properties: { receive_maximum: 10 })
      socket2 = mock_socket(conn_bytes)
      allow(TCPSocket).to receive(:new).and_return(socket2)
      allow(socket2).to receive(:write)
      client.connect
      expect(client.instance_variable_get(:@server_receive_maximum)).to eq(10)
    end

    it 'applies topic_alias_maximum from CONNACK properties' do
      conn_bytes = connack_bytes(properties: { topic_alias_maximum: 5 })
      socket2 = mock_socket(conn_bytes)
      allow(TCPSocket).to receive(:new).and_return(socket2)
      allow(socket2).to receive(:write)
      client.connect
      expect(client.instance_variable_get(:@topic_alias_maximum_out)).to eq(5)
    end

    it 'applies assigned_client_identifier from CONNACK properties' do
      conn_bytes = connack_bytes(properties: { assigned_client_identifier: 'server-given-id' })
      socket2 = mock_socket(conn_bytes)
      allow(TCPSocket).to receive(:new).and_return(socket2)
      allow(socket2).to receive(:write)
      client.connect
      expect(client.client_id).to eq('server-given-id')
    end

    it 'raises ProtocolException when CONNACK has non-zero reason_code' do
      conn_bytes = connack_bytes(reason_code: 0x87)
      socket3 = mock_socket(conn_bytes)
      allow(TCPSocket).to receive(:new).and_return(socket3)
      allow(socket3).to receive(:write)
      expect { client.connect }.to raise_error(MQTT::ProtocolException, /Not authorized/i)
    end

    it 'sends a CONNECT with clean_start flag' do
      client.clean_session = true
      written = ''
      allow(socket).to receive(:write) { |data| written += data }
      client.connect
      connect_pkt = MQTT::Packet.parse(written.b.dup, version: version)
      expect(connect_pkt.clean_session).to eq(true)
    end
  end

  describe '#disconnect' do
    let(:socket) { mock_socket(connack_bytes) }
    let(:written) { [] }

    before do
      allow(TCPSocket).to receive(:new).and_return(socket)
      allow(socket).to receive(:write) { |data| written << data }
      client.connect
      written.clear
    end

    it 'sends a DISCONNECT packet with reason_code 0x00 by default' do
      allow(socket).to receive(:close)
      client.disconnect
      disconnect_pkt = MQTT::Packet.parse(written.join.b.dup, version: version)
      expect(disconnect_pkt).to be_a(MQTT::Packet::Disconnect)
      # Default reason_code 0x00 results in empty body
    end

    it 'sends a DISCONNECT packet with a custom reason_code' do
      allow(socket).to receive(:close)
      client.disconnect(true, reason_code: 0x04)
      disconnect_pkt = MQTT::Packet.parse(written.join.b.dup, version: version)
      expect(disconnect_pkt).to be_a(MQTT::Packet::Disconnect)
      expect(disconnect_pkt.reason_code).to eq(0x04)
    end
  end

  describe '#publish with MQTT 5 properties' do
    let(:socket) { mock_socket(connack_bytes) }
    let(:written) { [] }

    before do
      allow(TCPSocket).to receive(:new).and_return(socket)
      allow(socket).to receive(:write) { |data| written << data }
      client.connect
      written.clear
    end

    it 'sends properties with a published message' do
      client.publish(
        'test/topic',
        'payload',
        false,
        0,
        properties: { content_type: 'text/plain', message_expiry_interval: 60 }
      )
      pub_pkt = MQTT::Packet.parse(written.join.b.dup, version: version)
      expect(pub_pkt).to be_a(MQTT::Packet::Publish)
      expect(pub_pkt.properties[:content_type]).to eq('text/plain')
      expect(pub_pkt.properties[:message_expiry_interval]).to eq(60)
    end
  end

  describe 'topic alias handling (MQTT 5)' do
    let(:socket) do
      mock_socket(connack_bytes(properties: { topic_alias_maximum: 10 }))
    end
    let(:written) { [] }

    before do
      allow(TCPSocket).to receive(:new).and_return(socket)
      allow(socket).to receive(:write) { |data| written << data }
      client.connect
      written.clear
    end

    it 'assigns a topic alias on first publish to a topic' do
      client.publish('sensor/temperature', 'hot')
      pub_pkt = MQTT::Packet.parse(written.join.b.dup, version: version)
      expect(pub_pkt.properties[:topic_alias]).to eq(1)
      expect(pub_pkt.topic).to eq('sensor/temperature')
    end

    it 'reuses the alias and sends empty topic on subsequent publish' do
      client.publish('sensor/temperature', 'hot')
      written.clear
      client.publish('sensor/temperature', 'cold')
      pub_pkt = MQTT::Packet.parse(written.join.b.dup, version: version)
      expect(pub_pkt.properties[:topic_alias]).to eq(1)
      expect(pub_pkt.topic).to eq('')
    end

    it 'increments alias for different topics' do
      client.publish('sensor/temperature', 'hot')
      written.clear
      client.publish('sensor/humidity', '60%')
      pub_pkt = MQTT::Packet.parse(written.join.b.dup, version: version)
      expect(pub_pkt.properties[:topic_alias]).to eq(2)
    end
  end

  describe 'incoming topic alias resolution' do
    let(:socket) { mock_socket(connack_bytes) }

    before do
      allow(TCPSocket).to receive(:new).and_return(socket)
      allow(socket).to receive(:write)
      client.connect
    end

    it 'resolves incoming topic alias in received publish packets' do
      # Simulate receiving a PUBLISH with topic + alias assignment
      pub1 = MQTT::Packet::Publish.new(
        version: version,
        topic: 'sensor/data',
        payload: 'first',
        properties: { topic_alias: 1 }
      )
      client.send(:resolve_incoming_topic_alias, pub1)
      expect(pub1.topic).to eq('sensor/data')

      # Now a packet with alias only (no topic)
      pub2 = MQTT::Packet::Publish.new(
        version: version,
        topic: '',
        payload: 'second',
        properties: { topic_alias: 1 }
      )
      client.send(:resolve_incoming_topic_alias, pub2)
      expect(pub2.topic).to eq('sensor/data')
    end

    it 'raises ProtocolException for an unknown incoming topic alias' do
      pub = MQTT::Packet::Publish.new(
        version: version,
        topic: '',
        payload: 'msg',
        properties: { topic_alias: 99 }
      )
      expect { client.send(:resolve_incoming_topic_alias, pub) }
        .to raise_error(MQTT::ProtocolException, /Unknown topic alias/)
    end
  end

  describe 'enhanced authentication (AUTH packet exchange)' do
    let(:auth_data_from_server) { "\x01\x02".b }
    let(:auth_response_data) { "\x03\x04".b }

    let(:auth_pkt) do
      MQTT::Packet::Auth.new(
        version: version,
        reason_code: 0x18,
        properties: {
          authentication_method: 'SCRAM-SHA-256',
          authentication_data: auth_data_from_server
        }
      ).to_s
    end

    let(:connack_after_auth) { connack_bytes }

    let(:socket) { mock_socket(auth_pkt + connack_after_auth) }
    let(:written) { [] }

    before do
      allow(TCPSocket).to receive(:new).and_return(socket)
      allow(socket).to receive(:write) { |data| written << data }
    end

    it 'handles the AUTH packet exchange and connects successfully' do
      auth_handler = ->(method, data) do
        expect(method).to eq('SCRAM-SHA-256')
        expect(data).to eq(auth_data_from_server)
        auth_response_data
      end

      client.authentication_method = 'SCRAM-SHA-256'
      client.connect(auth_handler: auth_handler)

      # The client should have sent CONNECT + AUTH response
      all_sent = written.join.b

      # First packet: CONNECT
      buf = all_sent.dup
      connect_pkt = MQTT::Packet.parse(buf, version: version)
      expect(connect_pkt).to be_a(MQTT::Packet::Connect)

      # Second packet: AUTH with Continue
      auth_response_pkt = MQTT::Packet.parse(buf, version: version)
      expect(auth_response_pkt).to be_a(MQTT::Packet::Auth)
      expect(auth_response_pkt.reason_code).to eq(0x18)
      expect(auth_response_pkt.properties[:authentication_data]).to eq(auth_response_data)
    end

    it 'raises ProtocolException if AUTH exchange received but no auth_handler provided' do
      client.connect rescue nil
      # With no auth_handler, receive_connack should raise
      # The socket will return an AUTH packet first
      socket2 = mock_socket(auth_pkt + connack_after_auth)
      allow(TCPSocket).to receive(:new).and_return(socket2)
      allow(socket2).to receive(:write)
      client2 = MQTT::Client.new(host: 'localhost', version: version, client_id: 'test2')
      expect { client2.connect }.to raise_error(MQTT::ProtocolException, /no auth_handler/i)
    end
  end

  describe 'backward compatibility: MQTT 3.1.1 client still works' do
    let(:v3_connack) do
      MQTT::Packet::Connack.new(version: '3.1.1', return_code: 0x00).to_s
    end
    let(:v3_socket) { mock_socket(v3_connack) }
    let(:v3_client) { MQTT::Client.new(host: 'localhost', version: '3.1.1', client_id: 'v3-client') }

    before do
      allow(TCPSocket).to receive(:new).and_return(v3_socket)
      allow(v3_socket).to receive(:write)
    end

    it 'connects using MQTT 3.1.1' do
      v3_client.connect
      expect(v3_client.v5?).to eq(false)
      expect(v3_client.connected?).to eq(true)
    end
  end
end
