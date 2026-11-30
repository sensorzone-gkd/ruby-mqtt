autoload :OpenSSL, 'openssl'
autoload :URI, 'uri'

# Client class for talking to an MQTT server
module MQTT
  class Client
    # Hostname of the remote server
    attr_accessor :host

    # Port number of the remote server
    attr_accessor :port

    # The version number of the MQTT protocol to use (default 3.1.1)
    # Use '5.0' for MQTT v5.0
    attr_accessor :version

    # Set to true to enable SSL/TLS encrypted communication
    #
    # Set to a symbol to use a specific variant of SSL/TLS.
    # Allowed values include:
    #
    # @example Using TLS 1.0
    #    client = Client.new('mqtt.example.com', :ssl => :TLSv1)
    # @see OpenSSL::SSL::SSLContext::METHODS
    attr_accessor :ssl

    # Set to false to skip tls hostname verification
    attr_accessor :verify_host

    # Time (in seconds) between pings to remote server (default is 15 seconds)
    attr_accessor :keep_alive

    # Set the 'Clean Session' flag when connecting? (default is true)
    # In MQTT 5 this is called 'Clean Start'
    attr_accessor :clean_session

    # Client Identifier
    attr_accessor :client_id

    # Number of seconds to wait for acknowledgement packets (default is 5 seconds)
    attr_accessor :ack_timeout

    # Number of seconds to connect to the server (default is 90 seconds)
    attr_accessor :connect_timeout

    # Username to authenticate to the server with
    attr_accessor :username

    # Password to authenticate to the server with
    attr_accessor :password

    # The topic that the Will message is published to
    attr_accessor :will_topic

    # Contents of message that is sent by server when client disconnect
    attr_accessor :will_payload

    # The QoS level of the will message sent by the server
    attr_accessor :will_qos

    # If the Will message should be retain by the server after it is sent
    attr_accessor :will_retain

    # MQTT 5: Properties to send with the CONNECT packet (Hash with symbol keys)
    attr_accessor :connect_properties

    # MQTT 5: Properties to include with the Will message
    attr_accessor :will_properties

    # MQTT 5: Session Expiry Interval (seconds). 0 = session ends on disconnect.
    # 0xFFFFFFFF = session never expires.
    attr_accessor :session_expiry_interval

    # MQTT 5: Maximum number of QoS>0 in-flight messages the client will accept from server.
    # Defaults to 65535 (no limit).
    attr_accessor :receive_maximum

    # MQTT 5: Maximum packet size the client will accept (bytes). nil = no limit.
    attr_accessor :maximum_packet_size

    # MQTT 5: Maximum number of topic aliases the client will accept from server.
    # 0 = topic aliases not accepted.
    attr_accessor :topic_alias_maximum

    # MQTT 5: Set to true to ask the server for response information in CONNACK.
    attr_accessor :request_response_information

    # MQTT 5: Set to false to suppress server-side problem information (default true).
    attr_accessor :request_problem_information

    # MQTT 5: User properties to send with CONNECT (Hash or Array of [key, value] pairs)
    attr_accessor :user_properties

    # MQTT 5: Authentication method for enhanced authentication
    attr_accessor :authentication_method

    # MQTT 5: Authentication data (binary string) for enhanced authentication
    attr_accessor :authentication_data

    # Last ping response time
    attr_reader :last_ping_response

    # Timeout between select polls (in seconds)
    SELECT_TIMEOUT = 0.5

    # Default attribute values
    ATTR_DEFAULTS = {
      :host => nil,
      :port => nil,
      :version => '3.1.1',
      :keep_alive => 15,
      :clean_session => true,
      :client_id => nil,
      :ack_timeout => 5,
      :connect_timeout => 30,
      :username => nil,
      :password => nil,
      :will_topic => nil,
      :will_payload => nil,
      :will_qos => 0,
      :will_retain => false,
      :ssl => false,
      :verify_host => true,
      # MQTT 5 defaults
      :connect_properties => {},
      :will_properties => {},
      :session_expiry_interval => 0,
      :receive_maximum => 65535,
      :maximum_packet_size => nil,
      :topic_alias_maximum => 0,
      :request_response_information => false,
      :request_problem_information => true,
      :user_properties => nil,
      :authentication_method => nil,
      :authentication_data => nil
    }

    # Create and connect a new MQTT Client
    #
    # Accepts the same arguments as creating a new client.
    # If a block is given, then it will be executed before disconnecting again.
    #
    # Example:
    #  MQTT::Client.connect('myserver.example.com') do |client|
    #    # do stuff here
    #  end
    #
    def self.connect(*args, &block)
      client = MQTT::Client.new(*args)
      client.connect(&block)
      client
    end

    # Generate a random client identifier
    # (using the characters 0-9 and a-z)
    def self.generate_client_id(prefix = 'ruby', length = 16)
      str = prefix.dup
      length.times do
        num = rand(36)
        # Adjust based on number or letter.
        num += num < 10 ? 48 : 87
        str += num.chr
      end
      str
    end

    # Create a new MQTT Client instance
    #
    # Accepts one of the following:
    # - a URI that uses the MQTT scheme
    # - a hostname and port
    # - a Hash containing attributes to be set on the new instance
    #
    # If no arguments are given then the method will look for a URI
    # in the MQTT_SERVER environment variable.
    #
    # Examples:
    #  client = MQTT::Client.new
    #  client = MQTT::Client.new('mqtt://myserver.example.com')
    #  client = MQTT::Client.new('mqtt://user:pass@myserver.example.com')
    #  client = MQTT::Client.new('myserver.example.com')
    #  client = MQTT::Client.new('myserver.example.com', 18830)
    #  client = MQTT::Client.new(:host => 'myserver.example.com')
    #  client = MQTT::Client.new(:host => 'myserver.example.com', :keep_alive => 30)
    #  client = MQTT::Client.new(:host => 'myserver.example.com', :version => '5.0')
    #
    def initialize(*args)
      attributes = args.last.is_a?(Hash) ? args.pop : {}

      # Set server URI from environment if present
      attributes.merge!(parse_uri(ENV['MQTT_SERVER'])) if args.length.zero? && ENV['MQTT_SERVER']

      if args.length >= 1
        case args[0]
        when URI
          attributes.merge!(parse_uri(args[0]))
        when %r{^mqtts?://}
          attributes.merge!(parse_uri(args[0]))
        else
          attributes[:host] = args[0]
        end
      end

      if args.length >= 2
        attributes[:port] = args[1] unless args[1].nil?
      end

      raise ArgumentError, 'Unsupported number of arguments' if args.length >= 3

      # Merge arguments with default values for attributes
      ATTR_DEFAULTS.merge(attributes).each_pair do |k, v|
        send("#{k}=", v)
      end

      # Set a default port number
      if @port.nil?
        @port = @ssl ? MQTT::DEFAULT_SSL_PORT : MQTT::DEFAULT_PORT
      end

      if @ssl
        require 'openssl'
        require 'mqtt/openssl_fix'
      end

      # Initialise private instance variables
      @last_ping_request = current_time
      @last_ping_response = current_time
      @socket = nil
      @read_queue = Queue.new
      @pubacks = {}
      @read_thread = nil
      @write_semaphore = Mutex.new
      @pubacks_semaphore = Mutex.new

      # MQTT 5: topic alias tracking (server-assigned aliases → topic names)
      @topic_alias_in = {}
      # MQTT 5: outgoing topic alias registry (topic name → alias number)
      @topic_alias_out = {}
      @next_topic_alias = 1

      # MQTT 5: flow control — semaphore tracking in-flight QoS>0 publishes
      # Initialised to server's receive_maximum from CONNACK
      @server_receive_maximum = 65535
      @in_flight_semaphore = Mutex.new
      @in_flight_count = 0
      @in_flight_cv = ConditionVariable.new

      # MQTT 5: enhanced authentication queue (for AUTH packet exchange)
      @auth_queue = Queue.new
    end

    # Returns true if this client is configured for MQTT 5.0
    def v5?
      @version == '5.0'
    end

    # In MQTT 5 the flag is called clean_start
    alias clean_start  clean_session
    alias clean_start= clean_session=

    # Get the OpenSSL context, that is used if SSL/TLS is enabled
    def ssl_context
      @ssl_context ||= OpenSSL::SSL::SSLContext.new
    end

    # Set a path to a file containing a PEM-format client certificate
    def cert_file=(path)
      self.cert = File.read(path)
    end

    # PEM-format client certificate
    def cert=(cert)
      ssl_context.cert = OpenSSL::X509::Certificate.new(cert)
    end

    # Set a path to a file containing a PEM-format client private key
    def key_file=(*args)
      path, passphrase = args.flatten
      ssl_context.key = OpenSSL::PKey.read(File.binread(path), passphrase)
    end

    # Set to a PEM-format client private key
    def key=(*args)
      cert, passphrase = args.flatten
      ssl_context.key = OpenSSL::PKey.read(cert, passphrase)
    end

    # Set a path to a file containing a PEM-format CA certificate and enable peer verification
    def ca_file=(path)
      ssl_context.ca_file = path
      ssl_context.verify_mode = OpenSSL::SSL::VERIFY_PEER unless path.nil?
    end

    # Set the Will for the client
    #
    # The will is a message that will be delivered by the server when the client dies.
    # The Will must be set before establishing a connection to the server
    def set_will(topic, payload, retain = false, qos = 0)
      self.will_topic = topic
      self.will_payload = payload
      self.will_retain = retain
      self.will_qos = qos
    end

    # Connect to the MQTT server
    # If a block is given, then yield to that block and then disconnect again.
    #
    # For MQTT 5 enhanced authentication, provide an auth_handler block:
    #   client.connect(auth_handler: ->(method, data) { compute_auth_response(data) })
    #
    def connect(clientid = nil, auth_handler: nil)
      @client_id = clientid unless clientid.nil?

      if @client_id.nil? || @client_id.empty?
        raise 'Must provide a client_id if clean_session is set to false' unless @clean_session

        # Empty client id is not allowed for version 3.1.0
        @client_id = MQTT::Client.generate_client_id if @version == '3.1.0'
      end

      raise 'No MQTT server host set when attempting to connect' if @host.nil?

      unless connected?
        # Create network socket
        tcp_socket = open_tcp_socket

        if @ssl
          # Set the protocol version
          ssl_context.ssl_version = @ssl if @ssl.is_a?(Symbol)

          @socket = OpenSSL::SSL::SSLSocket.new(tcp_socket, ssl_context)
          @socket.sync_close = true

          # Set hostname on secure socket for Server Name Indication (SNI)
          @socket.hostname = @host if @socket.respond_to?(:hostname=)

          @socket.connect

          @socket.post_connection_check(@host) if @verify_host
        else
          @socket = tcp_socket
        end

        # Build MQTT 5 connect properties
        conn_props = build_connect_properties

        # Construct a connect packet
        packet = MQTT::Packet::Connect.new(
          :version => @version,
          :clean_session => @clean_session,
          :keep_alive => @keep_alive,
          :client_id => @client_id,
          :username => @username,
          :password => @password,
          :will_topic => @will_topic,
          :will_payload => @will_payload,
          :will_qos => @will_qos,
          :will_retain => @will_retain,
          :properties => conn_props,
          :will_properties => @will_properties || {}
        )

        # Send packet
        send_packet(packet)

        # Receive response (handles AUTH exchange for MQTT 5)
        receive_connack(auth_handler: auth_handler)

        # Start packet reading thread
        @read_thread = Thread.new(Thread.current) do |parent|
          Thread.current[:parent] = parent
          receive_packet while connected?
        end
      end

      return unless block_given?

      # If a block is given, then yield and disconnect
      begin
        yield(self)
      ensure
        disconnect
      end
    end

    # Disconnect from the MQTT server.
    # If you don't want to say goodbye to the server, set send_msg to false.
    # For MQTT 5, you can pass a reason_code:
    #   client.disconnect(reason_code: 0x04)  # disconnect with will message
    def disconnect(send_msg = true, reason_code: 0x00)
      # Stop reading packets from the socket first
      @read_thread.kill if @read_thread && @read_thread.alive?
      @read_thread = nil

      return unless connected?

      # Close the socket if it is open
      if send_msg
        packet = MQTT::Packet::Disconnect.new(:version => @version)
        packet.reason_code = reason_code if v5?
        send_packet(packet)
      end
      @socket.close unless @socket.nil?
      handle_close
      @socket = nil
    end

    # Checks whether the client is connected to the server.
    def connected?
      !@socket.nil? && !@socket.closed?
    end

    # Publish a message on a particular topic to the MQTT server.
    #
    # For MQTT 5, you can pass properties:
    #   client.publish('topic', 'payload', false, 1,
    #     properties: { content_type: 'text/plain', response_topic: 'replies/1' })
    #
    # Topic aliases (MQTT 5): if topic_alias_maximum > 0 (negotiated in CONNACK),
    # the client automatically assigns and reuses topic aliases to reduce bandwidth.
    def publish(topic, payload = '', retain = false, qos = 0, properties: {})
      raise ArgumentError, 'Topic name cannot be nil' if topic.nil?
      raise ArgumentError, 'Topic name cannot be empty' if topic.empty?

      publish_topic = topic
      pub_props = properties.dup

      if v5? && @topic_alias_maximum_out > 0
        pub_props, publish_topic = apply_topic_alias(topic, pub_props)
      end

      packet = MQTT::Packet::Publish.new(
        :version => @version,
        :id => next_packet_id,
        :qos => qos,
        :retain => retain,
        :topic => publish_topic,
        :payload => payload,
        :properties => pub_props
      )

      if qos.positive?
        # MQTT 5: respect server's receive_maximum (flow control)
        wait_for_send_quota if v5?
        queue = wait_for_puback(packet.id)
        @in_flight_semaphore.synchronize { @in_flight_count += 1 } if v5?
      else
        queue = nil
      end

      res = send_packet(packet)

      return unless queue

      deadline = current_time + @ack_timeout

      loop do
        response = queue.pop
        case response
        when :read_timeout
          return -1 if current_time > deadline
        when :close
          return -1
        else
          @pubacks_semaphore.synchronize do
            @pubacks.delete packet.id
          end
          break
        end
      end

      res
    end

    # Send a subscribe message for one or more topics on the MQTT server.
    # The topics parameter should be one of the following:
    # * String: subscribe to one topic with QoS 0
    # * Array: subscribe to multiple topics with QoS 0
    # * Hash: subscribe to multiple topics where the key is the topic and the value is the QoS level
    #         For MQTT 5, the value can also be a Hash of subscription options
    #
    # For example:
    #   client.subscribe( 'a/b' )
    #   client.subscribe( 'a/b', 'c/d' )
    #   client.subscribe( ['a/b',0], ['c/d',1] )
    #   client.subscribe( 'a/b' => 0, 'c/d' => 1 )
    #   # MQTT 5:
    #   client.subscribe( 'a/b' => { qos: 1, no_local: true } )
    #
    def subscribe(*topics)
      packet = MQTT::Packet::Subscribe.new(
        :version => @version,
        :id => next_packet_id,
        :topics => topics
      )
      send_packet(packet)
    end

    # Return the next message received from the MQTT server.
    # An optional topic can be given to subscribe to.
    #
    # The method either returns the topic and message as an array:
    #   topic,message = client.get
    #
    # Or can be used with a block to keep processing messages:
    #   client.get('test') do |topic,payload|
    #     # Do stuff here
    #   end
    #
    def get(topic = nil, options = {})
      if block_given?
        get_packet(topic) do |packet|
          yield(packet.topic, packet.payload) unless packet.retain && options[:omit_retained]
        end
      else
        loop do
          # Wait for one packet to be available
          packet = get_packet(topic)
          return packet.topic, packet.payload unless packet.retain && options[:omit_retained]
        end
      end
    end

    # Return the next packet object received from the MQTT server.
    # An optional topic can be given to subscribe to.
    #
    # The method either returns a single packet:
    #   packet = client.get_packet
    #   puts packet.topic
    #
    # Or can be used with a block to keep processing messages:
    #   client.get_packet('test') do |packet|
    #     # Do stuff here
    #     puts packet.topic
    #   end
    #
    def get_packet(topic = nil)
      # Subscribe to a topic, if an argument is given
      subscribe(topic) unless topic.nil?

      if block_given?
        # Loop forever!
        loop do
          packet = @read_queue.pop
          yield(packet)
          puback_packet(packet) if packet.qos > 0
        end
      else
        # Wait for one packet to be available
        packet = @read_queue.pop
        puback_packet(packet) if packet.qos > 0
        return packet
      end
    end

    # Returns true if the incoming message queue is empty.
    def queue_empty?
      @read_queue.empty?
    end

    # Returns the length of the incoming message queue.
    def queue_length
      @read_queue.length
    end

    # Clear the incoming message queue.
    def clear_queue
      @read_queue.clear
    end

    # Send a unsubscribe message for one or more topics on the MQTT server
    def unsubscribe(*topics)
      topics = topics.first if topics.is_a?(Enumerable) && topics.count == 1

      packet = MQTT::Packet::Unsubscribe.new(
        :version => @version,
        :topics => topics,
        :id => next_packet_id
      )
      send_packet(packet)
    end

    # MQTT 5: Initiate a re-authentication with the server.
    # Sends an AUTH packet with reason_code 0x19 (Re-authenticate).
    # The auth_handler proc is called with (method, data) and should return response_data.
    def reauthenticate(auth_handler)
      raise 'Re-authentication requires MQTT 5.0' unless v5?
      raise 'authentication_method must be set for re-authentication' if @authentication_method.nil?

      packet = MQTT::Packet::Auth.new(
        :version => @version,
        :reason_code => 0x19,
        :properties => {
          authentication_method: @authentication_method,
          authentication_data: @authentication_data
        }.compact
      )
      send_packet(packet)
      handle_auth_exchange(auth_handler)
    end

    private

    # Build the MQTT 5 CONNECT properties hash from client attributes
    def build_connect_properties
      return {} unless v5?

      props = (@connect_properties || {}).dup
      props[:session_expiry_interval] = @session_expiry_interval if @session_expiry_interval && @session_expiry_interval != 0
      props[:receive_maximum] = @receive_maximum if @receive_maximum && @receive_maximum != 65535
      props[:maximum_packet_size] = @maximum_packet_size if @maximum_packet_size
      props[:topic_alias_maximum] = @topic_alias_maximum if @topic_alias_maximum && @topic_alias_maximum != 0
      props[:request_response_information] = 1 if @request_response_information
      props[:request_problem_information] = 0 unless @request_problem_information
      if @user_properties
        props[:user_property] = @user_properties.is_a?(Hash) ? @user_properties.to_a : @user_properties
      end
      if @authentication_method
        props[:authentication_method] = @authentication_method
        props[:authentication_data] = @authentication_data if @authentication_data
      end
      props
    end

    # Apply a topic alias to a publish packet's properties and topic.
    # Returns [updated_props, topic_to_send].
    # On first use: sends alias assignment (topic + alias in properties).
    # On subsequent use: sends empty topic with alias only.
    def apply_topic_alias(topic, props)
      if @topic_alias_out.key?(topic)
        alias_num = @topic_alias_out[topic]
        props = props.merge(topic_alias: alias_num)
        return [props, '']
      end

      if @next_topic_alias <= @topic_alias_maximum_out
        alias_num = @next_topic_alias
        @next_topic_alias += 1
        @topic_alias_out[topic] = alias_num
        props = props.merge(topic_alias: alias_num)
        return [props, topic]
      end

      [props, topic]
    end

    # Resolve an incoming topic alias (mutates the packet)
    def resolve_incoming_topic_alias(packet)
      return unless v5?

      alias_num = packet.properties[:topic_alias]
      return unless alias_num

      if packet.topic && !packet.topic.empty?
        @topic_alias_in[alias_num] = packet.topic
      elsif @topic_alias_in.key?(alias_num)
        packet.instance_variable_set(:@topic, @topic_alias_in[alias_num])
      else
        raise MQTT::ProtocolException, "Unknown topic alias: #{alias_num}"
      end
    end

    # Try to read a packet from the server
    # Also sends keep-alive ping packets.
    def receive_packet
      # Poll socket - is there data waiting?
      readable = packet_readable?
      handle_timeouts
      if readable
        # Yes - read in the packet (pass version so MQTT 5 packets decode correctly)
        packet = MQTT::Packet.read(@socket, version: @version)
        handle_packet packet
      end
      keep_alive!
    # Pass exceptions up to parent thread
    rescue ::Exception => exp
      unless @socket.nil?
        @socket.close
        @socket = nil
        handle_close
      end
      Thread.current[:parent].raise(exp)
    end

    def packet_readable?
      return IO.select([@socket], [], [], SELECT_TIMEOUT) unless @socket.is_a?(OpenSSL::SSL::SSLSocket)

      # OpenSSL and Ruby's buffering layer may already hold several MQTT
      # packets after one TLS read. Only poll TCP when SSL needs more data.
      byte = @socket.read_nonblock(1, :exception => false)
      case byte
      when :wait_readable
        IO.select([@socket], [], [], SELECT_TIMEOUT)
        false
      when :wait_writable
        IO.select([], [@socket], [], SELECT_TIMEOUT)
        false
      when nil
        raise MQTT::ProtocolException, 'Failed to read byte from socket'
      else
        @socket.ungetc(byte)
        true
      end
    end

    def wait_for_puback(id)
      @pubacks_semaphore.synchronize do
        @pubacks[id] = Queue.new
      end
    end

    def handle_packet(packet)
      if packet.class == MQTT::Packet::Publish
        resolve_incoming_topic_alias(packet) if v5?
        @read_queue.push(packet)
      elsif packet.class == MQTT::Packet::Pingresp
        @last_ping_response = current_time
      elsif packet.class == MQTT::Packet::Puback
        @in_flight_semaphore.synchronize do
          if @in_flight_count > 0
            @in_flight_count -= 1
            @in_flight_cv.signal
          end
        end if v5?
        @pubacks_semaphore.synchronize do
          @pubacks[packet.id] << packet if @pubacks[packet.id]
        end
      elsif v5? && packet.class == MQTT::Packet::Auth
        @auth_queue.push(packet)
      end
      # Ignore all other packets
      # FIXME: implement responses for QoS 2
    end

    def handle_timeouts
      @pubacks_semaphore.synchronize do
        @pubacks.each_value { |q| q << :read_timeout }
      end
    end

    def handle_close
      @pubacks_semaphore.synchronize do
        @pubacks.each_value { |q| q << :close }
      end
    end

    if Process.const_defined? :CLOCK_MONOTONIC
      def current_time
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    else
      # Support older Ruby
      def current_time
        Time.now.to_f
      end
    end

    def keep_alive!
      return unless @keep_alive > 0 && connected?

      response_timeout = (@keep_alive * 1.5).ceil
      if current_time >= @last_ping_request + @keep_alive
        packet = MQTT::Packet::Pingreq.new
        send_packet(packet)
        @last_ping_request = current_time
      elsif current_time > @last_ping_response + response_timeout
        raise MQTT::ProtocolException, "No Ping Response received for #{response_timeout} seconds"
      end
    end

    def puback_packet(packet)
      send_packet(MQTT::Packet::Puback.new(:version => @version, :id => packet.id))
    end

    # Read and check a connection acknowledgement packet
    # For MQTT 5 with enhanced authentication, handles the AUTH packet exchange.
    def receive_connack(auth_handler: nil)
      Timeout.timeout(@ack_timeout) do
        packet = MQTT::Packet.read(@socket, version: @version)

        # MQTT 5: may receive AUTH before CONNACK for enhanced authentication
        if v5? && packet.class == MQTT::Packet::Auth
          unless auth_handler
            raise MQTT::ProtocolException, 'Received AUTH packet but no auth_handler provided'
          end
          handle_auth_exchange(auth_handler, initial_packet: packet)
          # After the exchange, read the CONNACK
          packet = MQTT::Packet.read(@socket, version: @version)
        end

        if packet.class != MQTT::Packet::Connack
          raise MQTT::ProtocolException, "Response wasn't a connection acknowledgement: #{packet.class}"
        end

        if v5?
          # MQTT 5: check reason_code
          unless packet.success?
            @socket.close
            raise MQTT::ProtocolException, packet.return_msg
          end
          # Store server capabilities from CONNACK properties
          apply_connack_properties(packet.properties)
        else
          # MQTT 3.x: check return_code
          if packet.return_code != 0x00
            @socket.close
            raise MQTT::ProtocolException, packet.return_msg
          end
        end
      end
    end

    # Apply server capabilities received in CONNACK properties (MQTT 5)
    def apply_connack_properties(props)
      return if props.nil? || props.empty?

      @server_receive_maximum = props[:receive_maximum] || 65535
      @topic_alias_maximum_out = props[:topic_alias_maximum] || 0
      @server_keep_alive = props[:server_keep_alive]
      if @server_keep_alive
        @keep_alive = @server_keep_alive
      end
      assigned = props[:assigned_client_identifier]
      @client_id = assigned if assigned && !assigned.empty?

      # Reset topic alias state for new connection
      @topic_alias_in = {}
      @topic_alias_out = {}
      @next_topic_alias = 1
    end

    # Handle an AUTH packet exchange for enhanced authentication (MQTT 5)
    # auth_handler is a callable that receives (authentication_method, authentication_data)
    # and returns the response data (binary string or nil).
    def handle_auth_exchange(auth_handler, initial_packet: nil)
      auth_packet = initial_packet || @auth_queue.pop

      until auth_packet.reason_code == 0x00
        if auth_packet.reason_code != 0x18 # Continue authentication
          raise MQTT::ProtocolException, "Unexpected AUTH reason code: 0x%02X" % auth_packet.reason_code
        end

        method = auth_packet.properties[:authentication_method] || @authentication_method
        data = auth_packet.properties[:authentication_data]

        response_data = auth_handler.call(method, data)

        response_props = { authentication_method: method }
        response_props[:authentication_data] = response_data if response_data

        response = MQTT::Packet::Auth.new(
          :version => @version,
          :reason_code => 0x18,
          :properties => response_props
        )
        send_packet(response)

        auth_packet = MQTT::Packet.read(@socket, version: @version)
      end
    end

    # MQTT 5: Block until the server's receive_maximum allows another in-flight message
    def wait_for_send_quota
      @in_flight_semaphore.synchronize do
        while @in_flight_count >= @server_receive_maximum
          @in_flight_cv.wait(@in_flight_semaphore, @ack_timeout)
          raise MQTT::ProtocolException, 'Timed out waiting for send quota' if @in_flight_count >= @server_receive_maximum
        end
      end
    end

    # Send a packet to server
    def send_packet(data)
      # Raise exception if we aren't connected
      raise MQTT::NotConnectedException unless connected?

      # Only allow one thread to write to socket at a time
      @write_semaphore.synchronize do
        @socket.write(data.to_s)
      end
    end

    def parse_uri(uri)
      uri = URI.parse(uri) unless uri.is_a?(URI)
      if uri.scheme == 'mqtt'
        ssl = false
      elsif uri.scheme == 'mqtts'
        ssl = true
      else
        raise 'Only the mqtt:// and mqtts:// schemes are supported'
      end

      {
        :host => uri.host,
        :port => uri.port || nil,
        :username => uri.user ? URI::DEFAULT_PARSER.unescape(uri.user) : nil,
        :password => uri.password ? URI::DEFAULT_PARSER.unescape(uri.password) : nil,
        :ssl => ssl
      }
    end

    def next_packet_id
      @last_packet_id = (@last_packet_id || 0).next
      @last_packet_id = 1 if @last_packet_id > 0xffff
      @last_packet_id
    end

    def open_tcp_socket
      return TCPSocket.new @host, @port, connect_timeout: @connect_timeout if RUBY_VERSION.to_f >= 3.0

      begin
        Timeout.timeout(@connect_timeout) do
          return TCPSocket.new(@host, @port)
        end
      rescue Timeout::Error
        raise IO::TimeoutError, "Connection timed out for \"#{@host}\" port #{@port}" if defined? IO::TimeoutError
        raise Errno::ETIMEDOUT, "Connection timed out for \"#{@host}\" port #{@port}"
      end
    end

    # ---- Deprecated attributes and methods  ---- #
    public

    # @deprecated Please use {#host} instead
    def remote_host
      host
    end

    # @deprecated Please use {#host=} instead
    def remote_host=(args)
      self.host = args
    end

    # @deprecated Please use {#port} instead
    def remote_port
      port
    end

    # @deprecated Please use {#port=} instead
    def remote_port=(args)
      self.port = args
    end
  end
end
