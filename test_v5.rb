#!/usr/bin/env ruby
# encoding: BINARY
# Standalone validation test for MQTT 5 implementation

$LOAD_PATH.unshift File.join(File.dirname(__FILE__), 'lib')
require 'mqtt'

errors = []
total = 0

def assert_eq(desc, actual, expected)
  $total_tests = ($total_tests || 0) + 1
  if actual == expected
    print '.'
    true
  else
    puts "\nFAIL [#{desc}]: expected #{expected.inspect}, got #{actual.inspect}"
    false
  end
end

def assert_true(desc, condition)
  $total_tests = ($total_tests || 0) + 1
  if condition
    print '.'
    true
  else
    puts "\nFAIL [#{desc}]: expected truthy, got #{condition.inspect}"
    false
  end
end

def assert_raise(desc, klass)
  $total_tests = ($total_tests || 0) + 1
  begin
    yield
    puts "\nFAIL [#{desc}]: expected #{klass} to be raised"
    false
  rescue klass
    print '.'
    true
  end
end

failed = []

def run_test(name, failed)
  begin
    result = yield
    failed << name unless result
    result
  rescue => e
    puts "\nERROR [#{name}]: #{e.class}: #{e.message}"
    puts e.backtrace.first(5).join("\n")
    failed << name
    false
  end
end

# ============================================================================
# Properties framework
# ============================================================================
puts "\n--- Properties framework ---"

run_test('vbi encode 0', failed)   { assert_eq('vbi 0',       MQTT::Packet::Properties.encode_variable_byte_int(0),         "\x00".b) }
run_test('vbi encode 127', failed) { assert_eq('vbi 127',     MQTT::Packet::Properties.encode_variable_byte_int(127),       "\x7F".b) }
run_test('vbi encode 128', failed) { assert_eq('vbi 128',     MQTT::Packet::Properties.encode_variable_byte_int(128),       "\x80\x01".b) }
run_test('vbi encode 16383', failed){ assert_eq('vbi 16383',  MQTT::Packet::Properties.encode_variable_byte_int(16383),     "\xFF\x7F".b) }
run_test('vbi encode 268435455', failed){ assert_eq('vbi max',MQTT::Packet::Properties.encode_variable_byte_int(268435455), "\xFF\xFF\xFF\x7F".b) }

run_test('vbi decode 0', failed)   { v, c = MQTT::Packet::Properties.decode_variable_byte_int("\x00".b); assert_eq('val', v, 0) && assert_eq('bytes', c, 1) }
run_test('vbi decode 128', failed) { v, c = MQTT::Packet::Properties.decode_variable_byte_int("\x80\x01".b); assert_eq('val', v, 128) && assert_eq('bytes', c, 2) }

run_test('empty properties', failed) do
  encoded = MQTT::Packet::Properties.encode({})
  assert_eq('empty encoded', encoded, "\x00".b)
  decoded = MQTT::Packet::Properties.decode("\x00".b.dup)
  assert_eq('empty decoded', decoded, {})
end

run_test('byte property round-trip', failed) do
  r = MQTT::Packet::Properties.decode(MQTT::Packet::Properties.encode(payload_format_indicator: 1).dup)
  assert_eq('payload_format_indicator', r[:payload_format_indicator], 1)
end

run_test('four byte int round-trip', failed) do
  r = MQTT::Packet::Properties.decode(MQTT::Packet::Properties.encode(session_expiry_interval: 0xFFFFFFFF).dup)
  assert_eq('session_expiry_interval', r[:session_expiry_interval], 0xFFFFFFFF)
end

run_test('two byte int round-trip', failed) do
  r = MQTT::Packet::Properties.decode(MQTT::Packet::Properties.encode(receive_maximum: 1000).dup)
  assert_eq('receive_maximum', r[:receive_maximum], 1000)
end

run_test('utf8 string round-trip', failed) do
  r = MQTT::Packet::Properties.decode(MQTT::Packet::Properties.encode(content_type: 'application/json').dup)
  assert_eq('content_type', r[:content_type], 'application/json')
end

run_test('binary data round-trip', failed) do
  data = "\xDE\xAD\xBE\xEF".b
  r = MQTT::Packet::Properties.decode(MQTT::Packet::Properties.encode(correlation_data: data).dup)
  assert_eq('correlation_data', r[:correlation_data], data)
end

run_test('utf8 string pair round-trip', failed) do
  r = MQTT::Packet::Properties.decode(MQTT::Packet::Properties.encode(user_property: [['k1','v1'],['k2','v2']]).dup)
  assert_eq('user_property', r[:user_property], [['k1','v1'],['k2','v2']])
end

run_test('variable byte int property (subscription_identifier)', failed) do
  r = MQTT::Packet::Properties.decode(MQTT::Packet::Properties.encode(subscription_identifier: 42).dup)
  assert_eq('subscription_identifier', r[:subscription_identifier], 42)
end

run_test('repeatable subscription_identifier array', failed) do
  r = MQTT::Packet::Properties.decode(MQTT::Packet::Properties.encode(subscription_identifier: [1, 2, 3]).dup)
  assert_eq('subscription_identifier array', r[:subscription_identifier], [1, 2, 3])
end

run_test('multiple properties round-trip', failed) do
  props = {
    session_expiry_interval: 3600,
    receive_maximum: 50,
    topic_alias_maximum: 10,
    user_property: [['env', 'prod'], ['ver', '2']],
    reason_string: 'all good'
  }
  r = MQTT::Packet::Properties.decode(MQTT::Packet::Properties.encode(props).dup)
  assert_eq('sei', r[:session_expiry_interval], 3600) &&
  assert_eq('rm', r[:receive_maximum], 50) &&
  assert_eq('tam', r[:topic_alias_maximum], 10) &&
  assert_eq('up', r[:user_property], [['env', 'prod'], ['ver', '2']]) &&
  assert_eq('rs', r[:reason_string], 'all good')
end

# ============================================================================
# CONNECT v5
# ============================================================================
puts "\n--- CONNECT v5 ---"

run_test('Connect v5 protocol_level', failed) do
  pkt = MQTT::Packet::Connect.new(version: '5.0', client_id: 'test', keep_alive: 30)
  assert_eq('protocol_level', pkt.protocol_level, 0x05)
end

run_test('Connect v5 protocol_name', failed) do
  pkt = MQTT::Packet::Connect.new(version: '5.0', client_id: 'test', keep_alive: 30)
  assert_eq('protocol_name', pkt.protocol_name, 'MQTT')
end

run_test('Connect v5 clean_start alias', failed) do
  pkt = MQTT::Packet::Connect.new(version: '5.0', client_id: 'test')
  pkt.clean_start = false
  assert_eq('clean_session', pkt.clean_session, false)
end

run_test('Connect v5 round-trip minimal', failed) do
  pkt = MQTT::Packet::Connect.new(version: '5.0', client_id: 'client1', keep_alive: 30)
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('version', reparsed.version, '5.0') &&
  assert_eq('client_id', reparsed.client_id, 'client1') &&
  assert_eq('keep_alive', reparsed.keep_alive, 30) &&
  assert_eq('props empty', reparsed.properties, {})
end

run_test('Connect v5 with properties', failed) do
  pkt = MQTT::Packet::Connect.new(
    version: '5.0', client_id: 'c', keep_alive: 10,
    properties: { session_expiry_interval: 7200, receive_maximum: 100, topic_alias_maximum: 5 }
  )
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('sei', reparsed.properties[:session_expiry_interval], 7200) &&
  assert_eq('rm', reparsed.properties[:receive_maximum], 100) &&
  assert_eq('tam', reparsed.properties[:topic_alias_maximum], 5)
end

run_test('Connect v5 with will and will_properties', failed) do
  pkt = MQTT::Packet::Connect.new(
    version: '5.0', client_id: 'c', keep_alive: 10,
    will_topic: 'last/will', will_payload: 'bye', will_qos: 1,
    will_properties: { will_delay_interval: 30, content_type: 'text/plain' }
  )
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('will_topic', reparsed.will_topic, 'last/will') &&
  assert_eq('will_payload', reparsed.will_payload, 'bye') &&
  assert_eq('will_delay', reparsed.will_properties[:will_delay_interval], 30) &&
  assert_eq('will_ct', reparsed.will_properties[:content_type], 'text/plain')
end

run_test('Connect v5 with auth props', failed) do
  pkt = MQTT::Packet::Connect.new(
    version: '5.0', client_id: 'c', keep_alive: 10,
    properties: { authentication_method: 'SCRAM', authentication_data: "\x01\x02".b }
  )
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('auth_method', reparsed.properties[:authentication_method], 'SCRAM') &&
  assert_eq('auth_data', reparsed.properties[:authentication_data], "\x01\x02".b)
end

run_test('Connect v3.1.1 backward compat', failed) do
  pkt = MQTT::Packet::Connect.new(version: '3.1.1', client_id: 'old', keep_alive: 15)
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '3.1.1')
  assert_eq('version', reparsed.version, '3.1.1') &&
  assert_eq('protocol_level', reparsed.protocol_level, 4)
end

# ============================================================================
# CONNACK v5
# ============================================================================
puts "\n--- CONNACK v5 ---"

run_test('Connack success 0x00', failed) do
  pkt = MQTT::Packet::Connack.new(version: '5.0', reason_code: 0x00)
  assert_true('success?', pkt.success?)
end

run_test('Connack failure 0x87', failed) do
  pkt = MQTT::Packet::Connack.new(version: '5.0', reason_code: 0x87)
  assert_true('not success', !pkt.success?) &&
  assert_true('return_msg', pkt.return_msg.include?('Not authorized'))
end

run_test('Connack v5 round-trip with properties', failed) do
  pkt = MQTT::Packet::Connack.new(
    version: '5.0', reason_code: 0x00, session_present: true,
    properties: {
      receive_maximum: 100, topic_alias_maximum: 10,
      assigned_client_identifier: 'srv-id',
      server_keep_alive: 20
    }
  )
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('reason_code', reparsed.reason_code, 0x00) &&
  assert_true('session_present', reparsed.session_present) &&
  assert_eq('receive_maximum', reparsed.properties[:receive_maximum], 100) &&
  assert_eq('topic_alias_maximum', reparsed.properties[:topic_alias_maximum], 10) &&
  assert_eq('assigned_client_id', reparsed.properties[:assigned_client_identifier], 'srv-id')
end

run_test('Connack v3.1.1 backward compat', failed) do
  pkt = MQTT::Packet::Connack.new(version: '3.1.1', return_code: 0x00)
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '3.1.1')
  assert_eq('return_code', reparsed.return_code, 0x00) &&
  assert_true('success?', reparsed.success?)
end

# ============================================================================
# PUBLISH v5
# ============================================================================
puts "\n--- PUBLISH v5 ---"

run_test('Publish v5 no properties', failed) do
  pkt = MQTT::Packet::Publish.new(version: '5.0', topic: 'a/b', payload: 'hello')
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('topic', reparsed.topic, 'a/b') &&
  assert_eq('payload', reparsed.payload, 'hello') &&
  assert_eq('props', reparsed.properties, {})
end

run_test('Publish v5 with properties', failed) do
  pkt = MQTT::Packet::Publish.new(
    version: '5.0', topic: 'a/b', payload: 'data', qos: 1, id: 7,
    properties: {
      content_type: 'application/json',
      message_expiry_interval: 300,
      response_topic: 'resp/1',
      correlation_data: "\xFF".b,
      topic_alias: 2
    }
  )
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('topic', reparsed.topic, 'a/b') &&
  assert_eq('qos', reparsed.qos, 1) &&
  assert_eq('id', reparsed.id, 7) &&
  assert_eq('content_type', reparsed.properties[:content_type], 'application/json') &&
  assert_eq('message_expiry', reparsed.properties[:message_expiry_interval], 300) &&
  assert_eq('response_topic', reparsed.properties[:response_topic], 'resp/1') &&
  assert_eq('correlation_data', reparsed.properties[:correlation_data], "\xFF".b) &&
  assert_eq('topic_alias', reparsed.properties[:topic_alias], 2)
end

run_test('Publish v3.1.1 backward compat', failed) do
  pkt = MQTT::Packet::Publish.new(version: '3.1.1', topic: 'x', payload: 'y')
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '3.1.1')
  assert_eq('topic', reparsed.topic, 'x') &&
  assert_eq('payload', reparsed.payload, 'y')
end

# ============================================================================
# PUBACK/PUBREC/PUBREL/PUBCOMP v5
# ============================================================================
puts "\n--- ACK packets v5 ---"

[MQTT::Packet::Puback, MQTT::Packet::Pubrec, MQTT::Packet::Pubcomp].each do |klass|
  name = klass.name.split('::').last
  run_test("#{name} omits reason+props when 0x00", failed) do
    pkt = klass.new(version: '5.0', id: 1)
    assert_eq("#{name} body size", pkt.send(:encode_body).bytesize, 2)
  end

  run_test("#{name} v5 non-zero reason_code", failed) do
    pkt = klass.new(version: '5.0', id: 42, reason_code: 0x80, properties: { reason_string: 'err' })
    reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
    assert_eq("#{name} id", reparsed.id, 42) &&
    assert_eq("#{name} reason_code", reparsed.reason_code, 0x80) &&
    assert_eq("#{name} reason_string", reparsed.properties[:reason_string], 'err')
  end
end

run_test('Pubrel v5 reason_code 0x92', failed) do
  pkt = MQTT::Packet::Pubrel.new(version: '5.0', id: 7, reason_code: 0x92)
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('reason_code', reparsed.reason_code, 0x92)
end

# ============================================================================
# SUBSCRIBE v5
# ============================================================================
puts "\n--- SUBSCRIBE v5 ---"

run_test('Subscribe v5 full options', failed) do
  topics = {
    'sensor/+' => { qos: 1, no_local: true, retain_as_published: true, retain_handling: 2 }
  }
  pkt = MQTT::Packet::Subscribe.new(version: '5.0', id: 1, topics: topics,
    properties: { subscription_identifier: 3 })
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  opts = reparsed.topics[0][1]
  assert_eq('topic', reparsed.topics[0][0], 'sensor/+') &&
  assert_eq('qos', opts[:qos], 1) &&
  assert_eq('no_local', opts[:no_local], true) &&
  assert_eq('retain_as_published', opts[:retain_as_published], true) &&
  assert_eq('retain_handling', opts[:retain_handling], 2) &&
  assert_eq('sub_id', reparsed.properties[:subscription_identifier], 3)
end

run_test('Subscribe v5 multiple topics', failed) do
  pkt = MQTT::Packet::Subscribe.new(version: '5.0', id: 2, topics: {
    'a/b' => { qos: 0 },
    'c/d' => { qos: 2, no_local: false }
  })
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('topic_count', reparsed.topics.length, 2)
end

run_test('Subscribe v3.1.1 backward compat', failed) do
  pkt = MQTT::Packet::Subscribe.new(version: '3.1.1', id: 1, topics: { 'a/b' => 1 })
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '3.1.1')
  assert_eq('topics', reparsed.topics, [['a/b', 1]])
end

# ============================================================================
# SUBACK v5
# ============================================================================
puts "\n--- SUBACK v5 ---"

run_test('Suback v5 multiple reason codes', failed) do
  pkt = MQTT::Packet::Suback.new(version: '5.0', id: 1, return_codes: [0x01, 0x02, 0x80],
    properties: { reason_string: 'partial failure' })
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('return_codes', reparsed.return_codes, [0x01, 0x02, 0x80]) &&
  assert_eq('reason_string', reparsed.properties[:reason_string], 'partial failure')
end

# ============================================================================
# UNSUBSCRIBE/UNSUBACK v5
# ============================================================================
puts "\n--- UNSUBSCRIBE/UNSUBACK v5 ---"

run_test('Unsubscribe v5 with user_property', failed) do
  pkt = MQTT::Packet::Unsubscribe.new(version: '5.0', id: 1, topics: ['a/b'],
    properties: { user_property: [['reason', 'cleanup']] })
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('topics', reparsed.topics, ['a/b']) &&
  assert_eq('user_property', reparsed.properties[:user_property], [['reason', 'cleanup']])
end

run_test('Unsuback v5 with reason_codes and properties', failed) do
  pkt = MQTT::Packet::Unsuback.new(version: '5.0', id: 1, reason_codes: [0x00, 0x11],
    properties: { reason_string: 'done' })
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('reason_codes', reparsed.reason_codes, [0x00, 0x11]) &&
  assert_eq('reason_string', reparsed.properties[:reason_string], 'done')
end

# ============================================================================
# DISCONNECT v5
# ============================================================================
puts "\n--- DISCONNECT v5 ---"

run_test('Disconnect v5 empty body when 0x00', failed) do
  pkt = MQTT::Packet::Disconnect.new(version: '5.0')
  assert_eq('body', pkt.send(:encode_body), '')
end

run_test('Disconnect v5 reason_code 0x04', failed) do
  pkt = MQTT::Packet::Disconnect.new(version: '5.0', reason_code: 0x04)
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('reason_code', reparsed.reason_code, 0x04)
end

run_test('Disconnect v5 with properties', failed) do
  pkt = MQTT::Packet::Disconnect.new(version: '5.0', reason_code: 0x8B,
    properties: { reason_string: 'shutting down', session_expiry_interval: 0 })
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('reason_code', reparsed.reason_code, 0x8B) &&
  assert_eq('reason_string', reparsed.properties[:reason_string], 'shutting down')
end

run_test('Disconnect v3.1.1 empty body', failed) do
  pkt = MQTT::Packet::Disconnect.new(version: '3.1.1')
  assert_eq('bytesize', pkt.to_s.bytesize, 2)
end

# ============================================================================
# AUTH v5
# ============================================================================
puts "\n--- AUTH v5 ---"

run_test('Auth type_id is 15', failed) do
  pkt = MQTT::Packet::Auth.new(version: '5.0')
  assert_eq('type_id', pkt.type_id, 15)
end

run_test('Auth raises for v3.1.1', failed) do
  assert_raise('raise ArgumentError', ArgumentError) { MQTT::Packet::Auth.new(version: '3.1.1') }
end

run_test('Auth empty body when 0x00', failed) do
  pkt = MQTT::Packet::Auth.new(version: '5.0')
  assert_eq('body', pkt.send(:encode_body), '')
end

run_test('Auth 0x18 with auth props', failed) do
  pkt = MQTT::Packet::Auth.new(version: '5.0', reason_code: 0x18,
    properties: { authentication_method: 'SCRAM-SHA-256', authentication_data: "\x01\x02".b })
  reparsed = MQTT::Packet.parse(pkt.to_s.dup, version: '5.0')
  assert_eq('reason_code', reparsed.reason_code, 0x18) &&
  assert_eq('auth_method', reparsed.properties[:authentication_method], 'SCRAM-SHA-256') &&
  assert_eq('auth_data', reparsed.properties[:authentication_data], "\x01\x02".b)
end

run_test('PACKET_TYPES[15] is Auth', failed) do
  assert_eq('PACKET_TYPES[15]', MQTT::PACKET_TYPES[15], MQTT::Packet::Auth)
end

# ============================================================================
# Client v5 attributes
# ============================================================================
puts "\n--- Client v5 ---"

run_test('Client v5? true for 5.0', failed) do
  c = MQTT::Client.new(host: 'localhost', version: '5.0', client_id: 'test')
  assert_true('v5?', c.v5?)
end

run_test('Client v5? false for 3.1.1', failed) do
  c = MQTT::Client.new(host: 'localhost')
  assert_true('not v5?', !c.v5?)
end

run_test('Client MQTT 5 default attributes', failed) do
  c = MQTT::Client.new(host: 'localhost', version: '5.0')
  assert_eq('session_expiry_interval', c.session_expiry_interval, 0) &&
  assert_eq('receive_maximum', c.receive_maximum, 65535) &&
  assert_eq('topic_alias_maximum', c.topic_alias_maximum, 0) &&
  assert_eq('request_response_information', c.request_response_information, false) &&
  assert_eq('request_problem_information', c.request_problem_information, true)
end

run_test('Client clean_start alias', failed) do
  c = MQTT::Client.new(host: 'localhost', version: '5.0', clean_session: false)
  assert_eq('clean_start', c.clean_start, false) &&
  assert_eq('clean_session', c.clean_session, false)
end

# Summary
puts "\n"
puts "=" * 50
if failed.empty?
  puts "All #{$total_tests} tests passed!"
else
  puts "#{failed.length} FAILED: #{failed.join(', ')}"
  exit 1
end
