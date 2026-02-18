# encoding: BINARY

require 'mqtt/packet/properties'

module MQTT
  # Class representing a MQTT Packet
  # Performs binary encoding and decoding of headers
  class Packet
    # The version number of the MQTT protocol to use (default 3.1.1)
    attr_accessor :version

    # Identifier to link related control packets together
    attr_accessor :id

    # Array of 4 bits in the fixed header
    attr_accessor :flags

    # MQTT 5.0 properties hash (symbol keys, e.g. :session_expiry_interval)
    attr_accessor :properties

    # The length of the parsed packet body
    attr_reader :body_length

    # Default attribute values
    ATTR_DEFAULTS = {
      :version => '3.1.1',
      :id => 0,
      :body_length => nil,
      :properties => {}
    }

    # Read in a packet from a socket, optionally specifying the protocol version
    def self.read(socket, version: '3.1.1')
      # Read in the packet header and create a new packet object
      packet = create_from_header(read_byte(socket), version: version)
      packet.validate_flags

      # Read in the packet length
      multiplier = 1
      body_length = 0
      pos = 1

      loop do
        digit = read_byte(socket)
        body_length += ((digit & 0x7F) * multiplier)
        multiplier *= 0x80
        pos += 1
        break if (digit & 0x80).zero? || pos > 4
      end

      # Store the expected body length in the packet
      packet.instance_variable_set('@body_length', body_length)

      # Read in the packet body
      packet.parse_body(socket.read(body_length))

      packet
    end

    # Parse buffer into new packet object
    def self.parse(buffer, version: '3.1.1')
      packet = parse_header(buffer, version: version)
      packet.parse_body(buffer)
      packet
    end

    # Parse the header and create a new packet object of the correct type
    # The header is removed from the buffer passed into this function
    def self.parse_header(buffer, version: '3.1.1')
      # Check that the packet is a long as the minimum packet size
      if buffer.bytesize < 2
        raise ProtocolException, 'Invalid packet: less than 2 bytes long'
      end

      # Create a new packet object
      bytes = buffer.unpack('C5')
      packet = create_from_header(bytes.first, version: version)
      packet.validate_flags

      # Parse the packet length
      body_length = 0
      multiplier = 1
      pos = 1

      loop do
        if buffer.bytesize <= pos
          raise ProtocolException, 'The packet length header is incomplete'
        end

        digit = bytes[pos]
        body_length += ((digit & 0x7F) * multiplier)
        multiplier *= 0x80
        pos += 1
        break if (digit & 0x80).zero? || pos > 4
      end

      # Store the expected body length in the packet
      packet.instance_variable_set('@body_length', body_length)

      # Delete the fixed header from the raw packet passed in
      buffer.slice!(0...pos)

      packet
    end

    # Create a new packet object from the first byte of a MQTT packet
    def self.create_from_header(byte, version: '3.1.1')
      # Work out the class
      type_id = ((byte & 0xF0) >> 4)
      packet_class = MQTT::PACKET_TYPES[type_id]
      if packet_class.nil?
        raise ProtocolException, "Invalid packet type identifier: #{type_id}"
      end

      # Convert the last 4 bits of byte into array of true/false
      flags = (0..3).map { |i| byte & (2**i) != 0 }

      # Create a new packet object
      packet_class.new(:flags => flags, :version => version)
    end

    # Create a new empty packet
    def initialize(args = {})
      # We must set flags before the other values
      @flags = [false, false, false, false]
      @properties = {}
      update_attributes(ATTR_DEFAULTS.merge(args))
    end

    # Set packet attributes from a hash of attribute names and values
    def update_attributes(attr = {})
      attr.each_pair do |k, v|
        if v.is_a?(Array) || v.is_a?(Hash)
          send("#{k}=", v.dup)
        else
          send("#{k}=", v)
        end
      end
    end

    # Get the identifer for this packet type
    def type_id
      index = MQTT::PACKET_TYPES.index(self.class)
      raise "Invalid packet type: #{self.class}" if index.nil?
      index
    end

    # Get the name of the packet type as a string in capitals
    # (like the MQTT specification uses)
    #
    # Example: CONNACK
    def type_name
      self.class.name.split('::').last.upcase
    end

    # Set the protocol version number
    def version=(arg)
      @version = arg.to_s
    end

    # Set the length of the packet body
    def body_length=(arg)
      @body_length = arg.to_i
    end

    # Set the MQTT 5 properties hash
    def properties=(arg)
      @properties = arg || {}
    end

    # Returns true if this is a MQTT v5.0 packet
    def v5?
      @version == '5.0'
    end

    # Parse the body (variable header and payload) of a packet
    def parse_body(buffer)
      return if buffer.bytesize == body_length

      raise ProtocolException, "Failed to parse packet - input buffer (#{buffer.bytesize}) is not the same as the body length header (#{body_length})"
    end

    # Get serialisation of packet's body (variable header and payload)
    def encode_body
      '' # No body by default
    end

    # Serialise the packet
    def to_s
      # Encode the fixed header
      header = [
        ((type_id.to_i & 0x0F) << 4) |
          (flags[3] ? 0x8 : 0x0) |
          (flags[2] ? 0x4 : 0x0) |
          (flags[1] ? 0x2 : 0x0) |
          (flags[0] ? 0x1 : 0x0)
      ]

      # Get the packet's variable header and payload
      body = encode_body

      # Check that that packet isn't too big
      body_length = body.bytesize
      if body_length > 268_435_455
        raise 'Error serialising packet: body is more than 256MB'
      end

      # Build up the body length field bytes
      loop do
        digit = (body_length % 128)
        body_length = body_length.div(128)
        # if there are more digits to encode, set the top bit of this digit
        digit |= 0x80 if body_length > 0
        header.push(digit)
        break if body_length <= 0
      end

      # Convert header to binary and add on body
      header.pack('C*') + body
    end

    # Check that fixed header flags are valid for types that don't use the flags
    # @private
    def validate_flags
      return if flags == [false, false, false, false]

      raise ProtocolException, "Invalid flags in #{type_name} packet header"
    end

    # Returns a human readable string
    def inspect
      "\#<#{self.class}>"
    end

    # Read and unpack a single byte from a socket
    def self.read_byte(socket)
      byte = socket.getbyte
      raise ProtocolException, 'Failed to read byte from socket' if byte.nil?

      byte
    end

    protected

    # Encode an array of bytes and return them
    def encode_bytes(*bytes)
      bytes.pack('C*')
    end

    # Encode an array of bits and return them
    def encode_bits(bits)
      [bits.map { |b| b ? '1' : '0' }.join].pack('b*')
    end

    # Encode a 16-bit unsigned integer and return it
    def encode_short(val)
      raise 'Value too big for short' if val > 0xffff
      [val.to_i].pack('n')
    end

    # Encode a 32-bit unsigned integer and return it
    def encode_long(val)
      [val.to_i].pack('N')
    end

    # Encode a UTF-8 string and return it
    # (preceded by the length of the string)
    def encode_string(str)
      str = str.to_s.encode('UTF-8')

      # Force to binary, when assembling the packet
      str.force_encoding('ASCII-8BIT')
      encode_short(str.bytesize) + str
    end

    # Remove a 16-bit unsigned integer from the front of buffer
    def shift_short(buffer)
      bytes = buffer.slice!(0..1)
      bytes.unpack('n').first
    end

    # Remove one byte from the front of the string
    def shift_byte(buffer)
      buffer.slice!(0...1).unpack('C').first
    end

    # Remove 8 bits from the front of buffer
    def shift_bits(buffer)
      buffer.slice!(0...1).unpack('b8').first.split('').map { |b| b == '1' }
    end

    # Remove n bytes from the front of buffer
    def shift_data(buffer, bytes)
      buffer.slice!(0...bytes)
    end

    # Remove string from the front of buffer
    def shift_string(buffer)
      len = shift_short(buffer)
      str = shift_data(buffer, len)
      # Strings in MQTT are all UTF-8
      str.force_encoding('UTF-8')
    end

    # Encode MQTT 5 properties block; returns empty length prefix if not v5 or no properties
    def encode_properties(props = @properties)
      return '' unless v5?
      MQTT::Packet::Properties.encode(props || {})
    end

    # Decode MQTT 5 properties block from buffer (mutates buffer)
    def decode_properties(buffer)
      return {} unless v5?
      MQTT::Packet::Properties.decode(buffer)
    end

    ## PACKET SUBCLASSES ##

    # Class representing an MQTT Publish message
    class Publish < MQTT::Packet
      # Duplicate delivery flag
      attr_accessor :duplicate

      # Retain flag
      attr_accessor :retain

      # Quality of Service level (0, 1, 2)
      attr_accessor :qos

      # The topic name to publish to
      attr_accessor :topic

      # The data to be published
      attr_accessor :payload

      # Default attribute values
      ATTR_DEFAULTS = {
        :topic => nil,
        :payload => ''
      }

      # Create a new Publish packet
      def initialize(args = {})
        super(ATTR_DEFAULTS.merge(args))
      end

      def duplicate
        @flags[3]
      end

      # Set the DUP flag (true/false)
      def duplicate=(arg)
        @flags[3] = arg.is_a?(Integer) ? (arg == 0x1) : arg
      end

      def retain
        @flags[0]
      end

      # Set the retain flag (true/false)
      def retain=(arg)
        @flags[0] = arg.is_a?(Integer) ? (arg == 0x1) : arg
      end

      def qos
        (@flags[1] ? 0x01 : 0x00) | (@flags[2] ? 0x02 : 0x00)
      end

      # Set the Quality of Service level (0/1/2)
      def qos=(arg)
        @qos = arg.to_i
        raise "Invalid QoS value: #{@qos}" if @qos < 0 || @qos > 2

        @flags[1] = (arg & 0x01 == 0x01)
        @flags[2] = (arg & 0x02 == 0x02)
      end

      # Get serialisation of packet's body
      def encode_body
        body = ''
        if @topic.nil? || @topic.to_s.empty?
          raise 'Invalid topic name when serialising packet'
        end
        body += encode_string(@topic)
        body += encode_short(@id) unless qos.zero?
        body += encode_properties
        body += payload.to_s.dup.force_encoding('ASCII-8BIT')
        body
      end

      # Parse the body (variable header and payload) of a Publish packet
      def parse_body(buffer)
        super(buffer)
        @topic = shift_string(buffer)
        @id = shift_short(buffer) unless qos.zero?
        @properties = decode_properties(buffer)
        @payload = buffer
      end

      # Check that fixed header flags are valid for this packet type
      # @private
      def validate_flags
        raise ProtocolException, 'Invalid packet: QoS value of 3 is not allowed' if qos == 3
        raise ProtocolException, 'Invalid packet: DUP cannot be set for QoS 0' if qos.zero? && duplicate
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        "\#<#{self.class}: " \
          "d#{duplicate ? '1' : '0'}, " \
          "q#{qos}, " \
          "r#{retain ? '1' : '0'}, " \
          "m#{id}, " \
          "'#{topic}', " \
          "#{inspect_payload}>"
      end

      protected

      def inspect_payload
        str = payload.to_s
        if str.bytesize < 16 && str =~ /^[ -~]*$/
          "'#{str}'"
        else
          "... (#{str.bytesize} bytes)"
        end
      end
    end

    # Class representing an MQTT Connect Packet
    class Connect < MQTT::Packet
      # The name of the protocol
      attr_accessor :protocol_name

      # The version number of the protocol
      attr_accessor :protocol_level

      # The client identifier string
      attr_accessor :client_id

      # Set to false to keep a persistent session with the server (v3.1.x)
      # In MQTT 5, this is renamed clean_start
      attr_accessor :clean_session

      # Period the server should keep connection open for between pings
      attr_accessor :keep_alive

      # The topic name to send the Will message to
      attr_accessor :will_topic

      # The QoS level to send the Will message as
      attr_accessor :will_qos

      # Set to true to make the Will message retained
      attr_accessor :will_retain

      # The payload of the Will message
      attr_accessor :will_payload

      # The username for authenticating with the server
      attr_accessor :username

      # The password for authenticating with the server
      attr_accessor :password

      # MQTT 5: Will properties (separate from connection properties)
      attr_accessor :will_properties

      # Default attribute values
      ATTR_DEFAULTS = {
        :client_id => nil,
        :clean_session => true,
        :keep_alive => 15,
        :will_topic => nil,
        :will_qos => 0,
        :will_retain => false,
        :will_payload => '',
        :username => nil,
        :password => nil,
        :will_properties => {}
      }

      # In MQTT 5, clean_session is called clean_start
      alias clean_start  clean_session
      alias clean_start= clean_session=

      # Create a new Client Connect packet
      def initialize(args = {})
        super(ATTR_DEFAULTS.merge(args))

        if ['3.1.0', '3.1'].include?(version)
          self.protocol_name ||= 'MQIsdp'
          self.protocol_level ||= 0x03
        elsif version == '3.1.1'
          self.protocol_name ||= 'MQTT'
          self.protocol_level ||= 0x04
        elsif version == '5.0'
          self.protocol_name ||= 'MQTT'
          self.protocol_level ||= 0x05
        else
          raise ArgumentError, "Unsupported protocol version: #{version}"
        end
      end

      # Get serialisation of packet's body
      def encode_body
        body = ''

        if @version == '3.1.0'
          raise 'Client identifier too short while serialising packet' if @client_id.nil? || @client_id.bytesize < 1
          raise 'Client identifier too long when serialising packet' if @client_id.bytesize > 23
        end

        body += encode_string(@protocol_name)
        body += encode_bytes(@protocol_level.to_i)

        if @keep_alive < 0
          raise 'Invalid keep-alive value: cannot be less than 0'
        end

        # Set the Connect flags
        @connect_flags = 0
        @connect_flags |= 0x02 if @clean_session
        @connect_flags |= 0x04 unless @will_topic.nil?
        @connect_flags |= ((@will_qos & 0x03) << 3)
        @connect_flags |= 0x20 if @will_retain
        @connect_flags |= 0x40 unless @password.nil?
        @connect_flags |= 0x80 unless @username.nil?
        body += encode_bytes(@connect_flags)

        body += encode_short(@keep_alive)

        # MQTT 5: connection properties after keep_alive
        body += encode_properties if v5?

        # Payload
        body += encode_string(@client_id.to_s)

        unless will_topic.nil?
          # MQTT 5: will properties before will topic
          body += encode_properties(@will_properties || {}) if v5?
          body += encode_string(@will_topic)
          body += encode_string(@will_payload)
        end
        body += encode_string(@username) unless @username.nil?
        body += encode_string(@password) unless @password.nil?
        body
      end

      # Parse the body (variable header and payload) of a Connect packet
      def parse_body(buffer)
        super(buffer)
        @protocol_name = shift_string(buffer)
        @protocol_level = shift_byte(buffer).to_i
        if @protocol_name == 'MQIsdp' && @protocol_level == 3
          @version = '3.1.0'
        elsif @protocol_name == 'MQTT' && @protocol_level == 4
          @version = '3.1.1'
        elsif @protocol_name == 'MQTT' && @protocol_level == 5
          @version = '5.0'
        else
          raise ProtocolException, "Unsupported protocol: #{@protocol_name}/#{@protocol_level}"
        end

        @connect_flags = shift_byte(buffer)
        @clean_session = ((@connect_flags & 0x02) >> 1) == 0x01
        @keep_alive = shift_short(buffer)

        # MQTT 5: connection properties
        @properties = decode_properties(buffer) if v5?

        @client_id = shift_string(buffer)
        if ((@connect_flags & 0x04) >> 2) == 0x01
          # Last Will and Testament
          @will_qos = ((@connect_flags & 0x18) >> 3)
          @will_retain = ((@connect_flags & 0x20) >> 5) == 0x01
          # MQTT 5: will properties before will topic
          @will_properties = decode_properties(buffer) if v5?
          @will_topic = shift_string(buffer)
          @will_payload = shift_string(buffer)
        end
        if ((@connect_flags & 0x80) >> 7) == 0x01 && buffer.bytesize > 0
          @username = shift_string(buffer)
        end
        if ((@connect_flags & 0x40) >> 6) == 0x01 && buffer.bytesize > 0 # rubocop: disable Style/GuardClause
          @password = shift_string(buffer)
        end
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        str = "\#<#{self.class}: " \
              "keep_alive=#{keep_alive}"
        str += ', clean' if clean_session
        str += ", client_id='#{client_id}'"
        str += ", username='#{username}'" unless username.nil?
        str += ', password=...' unless password.nil?
        str + '>'
      end

      # ---- Deprecated attributes and methods  ---- #

      # @deprecated Please use {#protocol_level} instead
      def protocol_version
        protocol_level
      end

      # @deprecated Please use {#protocol_level=} instead
      def protocol_version=(args)
        self.protocol_level = args
      end
    end

    # Class representing an MQTT Connect Acknowledgment Packet
    class Connack < MQTT::Packet
      # Session Present flag
      attr_accessor :session_present

      # The return code (MQTT 3.x, defaults to 0 for connection accepted)
      attr_accessor :return_code

      # MQTT 5: Reason code (replaces return_code semantics)
      attr_accessor :reason_code

      # MQTT 5 reason codes
      REASON_CODES = {
        0x00 => 'Success',
        0x80 => 'Unspecified error',
        0x81 => 'Malformed packet',
        0x82 => 'Protocol error',
        0x83 => 'Implementation specific error',
        0x84 => 'Unsupported protocol version',
        0x85 => 'Client identifier not valid',
        0x86 => 'Bad user name or password',
        0x87 => 'Not authorized',
        0x88 => 'Server unavailable',
        0x89 => 'Server busy',
        0x8A => 'Banned',
        0x8C => 'Bad authentication method',
        0x90 => 'Topic name invalid',
        0x95 => 'Packet too large',
        0x97 => 'Quota exceeded',
        0x99 => 'Payload format invalid',
        0x9A => 'Retain not supported',
        0x9B => 'QoS not supported',
        0x9C => 'Use another server',
        0x9D => 'Server moved',
        0x9F => 'Connection rate exceeded'
      }.freeze

      # Default attribute values
      ATTR_DEFAULTS = { :return_code => 0x00, :reason_code => 0x00 }

      # Create a new Client Connect packet
      def initialize(args = {})
        # We must set flags before other attributes
        @connack_flags = [false, false, false, false, false, false, false, false]
        super(ATTR_DEFAULTS.merge(args))
      end

      # Get the Session Present flag
      def session_present
        @connack_flags[0]
      end

      # Set the Session Present flag
      def session_present=(arg)
        @connack_flags[0] = arg.is_a?(Integer) ? (arg == 0x1) : arg
      end

      # Get a string message corresponding to a return code (v3.x) or reason code (v5)
      def return_msg
        if v5?
          REASON_CODES[reason_code] || "Connection refused: reason code 0x%02X" % reason_code
        else
          case return_code
          when 0x00 then 'Connection Accepted'
          when 0x01 then 'Connection refused: unacceptable protocol version'
          when 0x02 then 'Connection refused: client identifier rejected'
          when 0x03 then 'Connection refused: server unavailable'
          when 0x04 then 'Connection refused: bad user name or password'
          when 0x05 then 'Connection refused: not authorised'
          else "Connection refused: error code #{return_code}"
          end
        end
      end

      # Returns the effective connection result code (normalised across v3/v5)
      def success?
        v5? ? reason_code == 0x00 : return_code == 0x00
      end

      # Get serialisation of packet's body
      def encode_body
        body = ''
        body += encode_bits(@connack_flags)
        if v5?
          body += encode_bytes(@reason_code.to_i)
          body += encode_properties
        else
          body += encode_bytes(@return_code.to_i)
        end
        body
      end

      # Parse the body (variable header and payload) of a Connect Acknowledgment packet
      def parse_body(buffer)
        super(buffer)
        @connack_flags = shift_bits(buffer)
        unless @connack_flags[1, 7] == [false, false, false, false, false, false, false]
          raise ProtocolException, 'Invalid flags in Connack variable header'
        end

        if v5?
          @reason_code = shift_byte(buffer)
          @return_code = @reason_code
          @properties = decode_properties(buffer)
        else
          @return_code = shift_byte(buffer)
          @reason_code = @return_code
          return if buffer.empty?
          raise ProtocolException, 'Extra bytes at end of Connect Acknowledgment packet'
        end
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        code = v5? ? @reason_code : @return_code
        "\#<#{self.class}: 0x%2.2X>" % code
      end
    end

    # Mixin for MQTT 5 ACK packets that carry a reason_code + properties
    # (Puback, Pubrec, Pubrel, Pubcomp)
    module AckWithReasonCode
      PUBACK_REASON_CODES = {
        0x00 => 'Success',
        0x10 => 'No matching subscribers',
        0x80 => 'Unspecified error',
        0x83 => 'Implementation specific error',
        0x87 => 'Not authorized',
        0x90 => 'Topic name invalid',
        0x91 => 'Packet identifier in use',
        0x97 => 'Quota exceeded',
        0x99 => 'Payload format invalid'
      }.freeze

      PUBREC_REASON_CODES = PUBACK_REASON_CODES.freeze

      PUBREL_REASON_CODES = {
        0x00 => 'Success',
        0x92 => 'Packet identifier not found'
      }.freeze

      PUBCOMP_REASON_CODES = PUBREL_REASON_CODES.freeze

      def self.included(base)
        base.instance_eval do
          attr_accessor :reason_code
        end
      end

      def encode_body_with_reason_code
        body = encode_short(@id)
        if v5?
          # Reason code + properties MAY be omitted if reason_code == 0x00 and no properties
          if @reason_code.to_i != 0x00 || !(@properties.nil? || @properties.empty?)
            body += encode_bytes(@reason_code.to_i)
            body += encode_properties
          end
        end
        body
      end

      def parse_body_with_reason_code(buffer, packet_name)
        @id = shift_short(buffer)
        if v5?
          if buffer.empty?
            @reason_code = 0x00
            @properties = {}
          else
            @reason_code = shift_byte(buffer)
            @properties = decode_properties(buffer)
          end
        else
          return if buffer.empty?
          raise ProtocolException, "Extra bytes at end of #{packet_name} packet"
        end
      end
    end

    # Class representing an MQTT Publish Acknowledgment packet
    class Puback < MQTT::Packet
      include AckWithReasonCode

      # Get serialisation of packet's body
      def encode_body
        encode_body_with_reason_code
      end

      # Parse the body (variable header and payload) of a packet
      def parse_body(buffer)
        super(buffer)
        parse_body_with_reason_code(buffer, 'Publish Acknowledgment')
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        "\#<#{self.class}: 0x%2.2X>" % id
      end
    end

    # Class representing an MQTT Publish Received packet
    class Pubrec < MQTT::Packet
      include AckWithReasonCode

      # Get serialisation of packet's body
      def encode_body
        encode_body_with_reason_code
      end

      # Parse the body (variable header and payload) of a packet
      def parse_body(buffer)
        super(buffer)
        parse_body_with_reason_code(buffer, 'Publish Received')
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        "\#<#{self.class}: 0x%2.2X>" % id
      end
    end

    # Class representing an MQTT Publish Release packet
    class Pubrel < MQTT::Packet
      include AckWithReasonCode

      # Default attribute values
      ATTR_DEFAULTS = {
        :flags => [false, true, false, false]
      }

      # Create a new Pubrel packet
      def initialize(args = {})
        super(ATTR_DEFAULTS.merge(args))
      end

      # Get serialisation of packet's body
      def encode_body
        encode_body_with_reason_code
      end

      # Parse the body (variable header and payload) of a packet
      def parse_body(buffer)
        super(buffer)
        parse_body_with_reason_code(buffer, 'Publish Release')
      end

      # Check that fixed header flags are valid for this packet type
      # @private
      def validate_flags
        return if @flags == [false, true, false, false]
        raise ProtocolException, 'Invalid flags in PUBREL packet header'
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        "\#<#{self.class}: 0x%2.2X>" % id
      end
    end

    # Class representing an MQTT Publish Complete packet
    class Pubcomp < MQTT::Packet
      include AckWithReasonCode

      # Get serialisation of packet's body
      def encode_body
        encode_body_with_reason_code
      end

      # Parse the body (variable header and payload) of a packet
      def parse_body(buffer)
        super(buffer)
        parse_body_with_reason_code(buffer, 'Publish Complete')
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        "\#<#{self.class}: 0x%2.2X>" % id
      end
    end

    # Class representing an MQTT Client Subscribe packet
    class Subscribe < MQTT::Packet
      # One or more topic filters to subscribe to
      # For MQTT 5, each element may be [topic, options_hash] instead of [topic, qos_int]
      attr_accessor :topics

      # Default attribute values
      ATTR_DEFAULTS = {
        :topics => [],
        :flags => [false, true, false, false]
      }

      # Create a new Subscribe packet
      def initialize(args = {})
        super(ATTR_DEFAULTS.merge(args))
      end

      # Set one or more topic filters for the Subscribe packet
      # The topics parameter should be one of the following:
      # * String: subscribe to one topic with QoS 0
      # * Array: subscribe to multiple topics with QoS 0
      # * Hash: subscribe to multiple topics where the key is the topic and the value is
      #         either an integer QoS or (MQTT 5) a Hash of subscription options:
      #           { qos: 1, no_local: false, retain_as_published: false, retain_handling: 0 }
      #
      # For example:
      #   packet.topics = 'a/b'
      #   packet.topics = ['a/b', 'c/d']
      #   packet.topics = [['a/b',0], ['c/d',1]]
      #   packet.topics = {'a/b' => 0, 'c/d' => 1}
      #   # MQTT 5 with full options:
      #   packet.topics = {'a/b' => { qos: 1, no_local: true }}
      #
      def topics=(value)
        # Get input into a consistent state
        input = value.is_a?(Array) ? value.flatten : [value]

        @topics = []
        until input.empty?
          item = input.shift
          if item.is_a?(Hash)
            item.each do |topic, opts|
              @topics << [topic.to_s, normalise_subscription_opts(opts)]
            end
          elsif item.is_a?(String)
            if input.first.is_a?(Integer) || input.first.is_a?(Hash)
              opts = input.shift
              @topics << [item, normalise_subscription_opts(opts)]
            else
              @topics << [item, 0]
            end
          else
            raise "Invalid topics input: #{value.inspect}"
          end
        end
        @topics
      end

      # Get serialisation of packet's body
      def encode_body
        raise 'no topics given when serialising packet' if @topics.empty?
        body = encode_short(@id)
        body += encode_properties if v5?
        topics.each do |item|
          body += encode_string(item[0])
          body += encode_bytes(subscription_options_byte(item[1]))
        end
        body
      end

      # Parse the body (variable header and payload) of a packet
      def parse_body(buffer)
        super(buffer)
        @id = shift_short(buffer)
        @properties = decode_properties(buffer) if v5?
        @topics = []
        while buffer.bytesize > 0
          topic_name = shift_string(buffer)
          opts_byte = shift_byte(buffer)
          @topics << [topic_name, parse_subscription_options(opts_byte)]
        end
      end

      # Check that fixed header flags are valid for this packet type
      # @private
      def validate_flags
        return if @flags == [false, true, false, false]
        raise ProtocolException, 'Invalid flags in SUBSCRIBE packet header'
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        _str = "\#<#{self.class}: 0x%2.2X, %s>" % [
          id,
          topics.map { |t| "'#{t[0]}':#{t[1].inspect}" }.join(', ')
        ]
      end

      private

      # Normalise subscription options to an integer (v3) or Hash (v5)
      def normalise_subscription_opts(opts)
        return opts.to_i if opts.is_a?(Integer)
        return opts if opts.is_a?(Hash)
        opts.to_i
      end

      # Encode subscription options to a single byte
      # v3: just QoS (0-2) as integer
      # v5: Hash with :qos, :no_local, :retain_as_published, :retain_handling
      def subscription_options_byte(opts)
        if opts.is_a?(Hash)
          byte = (opts[:qos] || 0) & 0x03
          byte |= 0x04 if opts[:no_local]
          byte |= 0x08 if opts[:retain_as_published]
          byte |= ((opts[:retain_handling] || 0) & 0x03) << 4
          byte
        else
          opts.to_i & 0x03
        end
      end

      # Parse subscription options byte into an integer (v3) or Hash (v5)
      def parse_subscription_options(byte)
        return byte & 0x03 unless v5?

        {
          qos: byte & 0x03,
          no_local: (byte & 0x04) != 0,
          retain_as_published: (byte & 0x08) != 0,
          retain_handling: (byte >> 4) & 0x03
        }
      end
    end

    # Class representing an MQTT Subscribe Acknowledgment packet
    class Suback < MQTT::Packet
      # An array of return codes / reason codes, ordered by the topics that were subscribed to
      attr_accessor :return_codes

      # MQTT 5 reason codes for SUBACK
      REASON_CODES = {
        0x00 => 'Granted QoS 0',
        0x01 => 'Granted QoS 1',
        0x02 => 'Granted QoS 2',
        0x80 => 'Unspecified error',
        0x83 => 'Implementation specific error',
        0x87 => 'Not authorized',
        0x8F => 'Topic filter invalid',
        0x91 => 'Packet identifier in use',
        0x97 => 'Quota exceeded',
        0x9E => 'Shared subscriptions not supported',
        0xA1 => 'Subscription identifiers not supported',
        0xA2 => 'Wildcard subscriptions not supported'
      }.freeze

      # Default attribute values
      ATTR_DEFAULTS = {
        :return_codes => []
      }

      # Create a new Subscribe Acknowledgment packet
      def initialize(args = {})
        super(ATTR_DEFAULTS.merge(args))
      end

      # Set the granted QoS / reason code for each of the topics that were subscribed to
      # Can either be an integer or an array of integers.
      def return_codes=(value)
        if value.is_a?(Array)
          @return_codes = value
        elsif value.is_a?(Integer)
          @return_codes = [value]
        else
          raise 'return_codes should be an integer or an array of return codes'
        end
      end

      # Get serialisation of packet's body
      def encode_body
        if @return_codes.empty?
          raise 'no granted QoS given when serialising packet'
        end
        body = encode_short(@id)
        body += encode_properties if v5?
        return_codes.each { |rc| body += encode_bytes(rc) }
        body
      end

      # Parse the body (variable header and payload) of a packet
      def parse_body(buffer)
        super(buffer)
        @id = shift_short(buffer)
        @properties = decode_properties(buffer) if v5?
        @return_codes << shift_byte(buffer) while buffer.bytesize > 0
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        "\#<#{self.class}: 0x%2.2X, rc=%s>" % [id, return_codes.map { |rc| '0x%2.2X' % rc }.join(',')]
      end

      # ---- Deprecated attributes and methods  ---- #

      # @deprecated Please use {#return_codes} instead
      def granted_qos
        return_codes
      end

      # @deprecated Please use {#return_codes=} instead
      def granted_qos=(args)
        self.return_codes = args
      end
    end

    # Class representing an MQTT Client Unsubscribe packet
    class Unsubscribe < MQTT::Packet
      # One or more topic paths to unsubscribe from
      attr_accessor :topics

      # Default attribute values
      ATTR_DEFAULTS = {
        :topics => [],
        :flags => [false, true, false, false]
      }

      # Create a new Unsubscribe packet
      def initialize(args = {})
        super(ATTR_DEFAULTS.merge(args))
      end

      # Set one or more topic paths to unsubscribe from
      def topics=(value)
        @topics = value.is_a?(Array) ? value : [value]
      end

      # Get serialisation of packet's body
      def encode_body
        raise 'no topics given when serialising packet' if @topics.empty?
        body = encode_short(@id)
        body += encode_properties if v5?
        topics.each { |topic| body += encode_string(topic) }
        body
      end

      # Parse the body (variable header and payload) of a packet
      def parse_body(buffer)
        super(buffer)
        @id = shift_short(buffer)
        @properties = decode_properties(buffer) if v5?
        @topics << shift_string(buffer) while buffer.bytesize > 0
      end

      # Check that fixed header flags are valid for this packet type
      # @private
      def validate_flags
        return if @flags == [false, true, false, false]
        raise ProtocolException, 'Invalid flags in UNSUBSCRIBE packet header'
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        "\#<#{self.class}: 0x%2.2X, %s>" % [
          id,
          topics.map { |t| "'#{t}'" }.join(', ')
        ]
      end
    end

    # Class representing an MQTT Unsubscribe Acknowledgment packet
    class Unsuback < MQTT::Packet
      # MQTT 5: reason codes per unsubscribed topic
      attr_accessor :reason_codes

      # MQTT 5 reason codes for UNSUBACK
      REASON_CODES = {
        0x00 => 'Success',
        0x11 => 'No subscription found',
        0x80 => 'Unspecified error',
        0x83 => 'Implementation specific error',
        0x87 => 'Not authorized',
        0x8F => 'Topic filter invalid',
        0x91 => 'Packet identifier in use'
      }.freeze

      # Default attribute values
      ATTR_DEFAULTS = {
        :reason_codes => []
      }

      # Create a new Unsubscribe Acknowledgment packet
      def initialize(args = {})
        super(ATTR_DEFAULTS.merge(args))
      end

      def reason_codes=(value)
        @reason_codes = value.is_a?(Array) ? value : [value]
      end

      # Get serialisation of packet's body
      def encode_body
        body = encode_short(@id)
        if v5?
          body += encode_properties
          @reason_codes.each { |rc| body += encode_bytes(rc) }
        end
        body
      end

      # Parse the body (variable header and payload) of a packet
      def parse_body(buffer)
        super(buffer)
        @id = shift_short(buffer)
        if v5?
          @properties = decode_properties(buffer)
          @reason_codes = []
          @reason_codes << shift_byte(buffer) while buffer.bytesize > 0
        else
          return if buffer.empty?
          raise ProtocolException, 'Extra bytes at end of Unsubscribe Acknowledgment packet'
        end
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        "\#<#{self.class}: 0x%2.2X>" % id
      end
    end

    # Class representing an MQTT Ping Request packet
    class Pingreq < MQTT::Packet
      # Create a new Ping Request packet
      def initialize(args = {})
        super(args)
      end

      # Check the body
      def parse_body(buffer)
        super(buffer)

        return if buffer.empty?
        raise ProtocolException, 'Extra bytes at end of Ping Request packet'
      end
    end

    # Class representing an MQTT Ping Response packet
    class Pingresp < MQTT::Packet
      # Create a new Ping Response packet
      def initialize(args = {})
        super(args)
      end

      # Check the body
      def parse_body(buffer)
        super(buffer)

        return if buffer.empty?
        raise ProtocolException, 'Extra bytes at end of Ping Response packet'
      end
    end

    # Class representing an MQTT Client Disconnect packet
    class Disconnect < MQTT::Packet
      # MQTT 5: reason code for the disconnect
      attr_accessor :reason_code

      # MQTT 5 reason codes for DISCONNECT
      REASON_CODES = {
        0x00 => 'Normal disconnection',
        0x04 => 'Disconnect with will message',
        0x80 => 'Unspecified error',
        0x81 => 'Malformed packet',
        0x82 => 'Protocol error',
        0x83 => 'Implementation specific error',
        0x87 => 'Not authorized',
        0x89 => 'Server busy',
        0x8B => 'Server shutting down',
        0x8D => 'Keep alive timeout',
        0x8E => 'Session taken over',
        0x8F => 'Topic filter invalid',
        0x90 => 'Topic name invalid',
        0x93 => 'Receive maximum exceeded',
        0x94 => 'Topic alias invalid',
        0x95 => 'Packet too large',
        0x96 => 'Message rate too high',
        0x97 => 'Quota exceeded',
        0x98 => 'Administrative action',
        0x99 => 'Payload format invalid',
        0x9A => 'Retain not supported',
        0x9B => 'QoS not supported',
        0x9C => 'Use another server',
        0x9D => 'Server moved',
        0x9E => 'Shared subscriptions not supported',
        0x9F => 'Connection rate exceeded',
        0xA0 => 'Maximum connect time',
        0xA1 => 'Subscription identifiers not supported',
        0xA2 => 'Wildcard subscriptions not supported'
      }.freeze

      # Default attribute values
      ATTR_DEFAULTS = { :reason_code => 0x00 }

      # Create a new Client Disconnect packet
      def initialize(args = {})
        super(ATTR_DEFAULTS.merge(args))
      end

      # Get serialisation of packet's body
      def encode_body
        if v5?
          # Reason code + properties MAY be omitted if reason_code == 0x00 and no properties
          if @reason_code.to_i != 0x00 || !(@properties.nil? || @properties.empty?)
            encode_bytes(@reason_code.to_i) + encode_properties
          else
            ''
          end
        else
          ''
        end
      end

      # Parse the body (variable header and payload) of a packet
      def parse_body(buffer)
        super(buffer)
        if v5?
          if buffer.empty?
            @reason_code = 0x00
            @properties = {}
          else
            @reason_code = shift_byte(buffer)
            @properties = decode_properties(buffer)
          end
        else
          return if buffer.empty?
          raise ProtocolException, 'Extra bytes at end of Disconnect packet'
        end
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        if v5?
          "\#<#{self.class}: rc=0x%2.2X>" % @reason_code.to_i
        else
          "\#<#{self.class}>"
        end
      end
    end

    # Class representing an MQTT 5 Authentication packet (type 0x0F)
    # Not valid in MQTT 3.x
    class Auth < MQTT::Packet
      # Reason code for the AUTH packet
      attr_accessor :reason_code

      # AUTH reason codes
      REASON_CODES = {
        0x00 => 'Success',
        0x18 => 'Continue authentication',
        0x19 => 'Re-authenticate'
      }.freeze

      # Default attribute values
      ATTR_DEFAULTS = { :reason_code => 0x00 }

      def initialize(args = {})
        super(ATTR_DEFAULTS.merge(args))
        raise ArgumentError, 'AUTH packet is only valid for MQTT 5.0' unless version == '5.0'
      end

      # Get serialisation of packet's body
      def encode_body
        # Reason code + properties MAY be omitted if reason_code == 0x00 and no properties
        if @reason_code.to_i != 0x00 || !(@properties.nil? || @properties.empty?)
          encode_bytes(@reason_code.to_i) + encode_properties
        else
          ''
        end
      end

      # Parse the body (variable header and payload) of a packet
      def parse_body(buffer)
        super(buffer)
        if buffer.empty?
          @reason_code = 0x00
          @properties = {}
        else
          @reason_code = shift_byte(buffer)
          @properties = decode_properties(buffer)
        end
      end

      # Returns a human readable string, summarising the properties of the packet
      def inspect
        "\#<#{self.class}: rc=0x%2.2X>" % @reason_code.to_i
      end
    end

    # ---- Deprecated attributes and methods  ---- #
    public

    # @deprecated Please use {#id} instead
    def message_id
      id
    end

    # @deprecated Please use {#id=} instead
    def message_id=(args)
      self.id = args
    end
  end

  # An enumeration of the MQTT packet types
  PACKET_TYPES = [
    nil,
    MQTT::Packet::Connect,
    MQTT::Packet::Connack,
    MQTT::Packet::Publish,
    MQTT::Packet::Puback,
    MQTT::Packet::Pubrec,
    MQTT::Packet::Pubrel,
    MQTT::Packet::Pubcomp,
    MQTT::Packet::Subscribe,
    MQTT::Packet::Suback,
    MQTT::Packet::Unsubscribe,
    MQTT::Packet::Unsuback,
    MQTT::Packet::Pingreq,
    MQTT::Packet::Pingresp,
    MQTT::Packet::Disconnect,
    MQTT::Packet::Auth
  ]
end
