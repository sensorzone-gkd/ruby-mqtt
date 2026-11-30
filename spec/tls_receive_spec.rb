require_relative 'spec_helper'
require 'mqtt'

describe 'receiving MQTT packets over TLS' do
  it 'delivers and acknowledges a burst without a subsequent broker write' do
    key = OpenSSL::PKey::RSA.new(2048)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 1
    cert.subject = cert.issuer = OpenSSL::X509::Name.parse('/CN=localhost')
    cert.public_key = key.public_key
    cert.not_before = Time.now - 60
    cert.not_after = Time.now + 3600
    cert.add_extension(OpenSSL::X509::ExtensionFactory.new.create_extension('subjectAltName', 'DNS:localhost'))
    cert.sign(key, OpenSSL::Digest::SHA256.new)

    tcp = TCPServer.new('127.0.0.1', 0)
    context = OpenSSL::SSL::SSLContext.new
    context.key = key
    context.cert = cert
    tls = OpenSSL::SSL::SSLServer.new(tcp, context)
    version = '5.0'
    ids = (1..12).to_a

    socket = nil
    broker = Thread.new do
      socket = tls.accept
      MQTT::Packet.read(socket, :version => version)
      socket.write(MQTT::Packet::Connack.new(:version => version).to_s)
      subscription = MQTT::Packet.read(socket, :version => version)
      ack = MQTT::Packet::Suback.new(:version => version, :id => subscription.id, :return_codes => [1])
      publishes = ids.map do |id|
        MQTT::Packet::Publish.new(:version => version, :topic => 'test/burst',
                                  :payload => id.to_s, :id => id, :qos => 1)
      end
      socket.write(([ack] + publishes).map(&:to_s).join)
      ids.map { MQTT::Packet.read(socket, :version => version).id }
    end

    client = MQTT::Client.new('localhost', :port => tcp.addr[1], :ssl => true,
                              :version => version, :client_id => 'test', :keep_alive => 0)
    store = OpenSSL::X509::Store.new
    store.add_cert(cert)
    client.ssl_context.set_params(:cert_store => store)
    Timeout.timeout(5) do
      client.connect
      client.subscribe('test/burst' => 1)
      expect(ids.map { client.get.last }).to eq(ids.map(&:to_s))
      expect(broker.value).to eq(ids)
    end
  ensure
    client.disconnect if client && client.connected?
    broker.kill.join if broker
    socket.close if socket
    tcp.close if tcp
  end
end
