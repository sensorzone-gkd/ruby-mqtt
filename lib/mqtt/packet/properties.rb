# encoding: BINARY
# MQTT v5.0 Properties framework (Section 2.2.2 of the MQTT 5.0 specification)

module MQTT
  class Packet
    module Properties
      # Property identifier → [encoding_type, symbolic_name]
      # encoding types: :byte, :two_byte_int, :four_byte_int, :variable_byte_int,
      #                 :utf8_string, :binary_data, :utf8_string_pair
      PROPERTY_MAP = {
        0x01 => [:byte,             :payload_format_indicator],
        0x02 => [:four_byte_int,    :message_expiry_interval],
        0x03 => [:utf8_string,      :content_type],
        0x08 => [:utf8_string,      :response_topic],
        0x09 => [:binary_data,      :correlation_data],
        0x0B => [:variable_byte_int, :subscription_identifier],
        0x11 => [:four_byte_int,    :session_expiry_interval],
        0x12 => [:utf8_string,      :assigned_client_identifier],
        0x13 => [:two_byte_int,     :server_keep_alive],
        0x15 => [:utf8_string,      :authentication_method],
        0x16 => [:binary_data,      :authentication_data],
        0x17 => [:byte,             :request_problem_information],
        0x18 => [:four_byte_int,    :will_delay_interval],
        0x19 => [:byte,             :request_response_information],
        0x1A => [:utf8_string,      :response_information],
        0x1C => [:utf8_string,      :server_reference],
        0x1F => [:utf8_string,      :reason_string],
        0x21 => [:two_byte_int,     :receive_maximum],
        0x22 => [:two_byte_int,     :topic_alias_maximum],
        0x23 => [:two_byte_int,     :topic_alias],
        0x24 => [:byte,             :maximum_qos],
        0x25 => [:byte,             :retain_available],
        0x26 => [:utf8_string_pair, :user_property],
        0x27 => [:four_byte_int,    :maximum_packet_size],
        0x28 => [:byte,             :wildcard_subscription_available],
        0x29 => [:byte,             :subscription_identifiers_available],
        0x2A => [:byte,             :shared_subscription_available]
      }.freeze

      # Reverse lookup: symbolic_name → property_id
      NAME_TO_ID = PROPERTY_MAP.each_with_object({}) do |(id, (_, name)), h|
        h[name] = id
      end.freeze

      # Encode a variable-length integer (used for remaining length and property length)
      def self.encode_variable_byte_int(value)
        raise ArgumentError, "Value #{value} is too large for variable byte integer" if value > 268_435_455

        result = ''.b
        loop do
          byte = value % 128
          value /= 128
          byte |= 0x80 if value > 0
          result << [byte].pack('C')
          break if value <= 0
        end
        result
      end

      # Decode a variable-length integer from the start of a binary buffer.
      # Returns [decoded_value, bytes_consumed].
      def self.decode_variable_byte_int(buffer, offset = 0)
        multiplier = 1
        value = 0
        bytes_read = 0

        loop do
          raise MQTT::ProtocolException, 'Malformed variable byte integer' if offset + bytes_read >= buffer.bytesize

          byte = buffer.getbyte(offset + bytes_read)
          bytes_read += 1
          value += (byte & 0x7F) * multiplier
          multiplier *= 128
          raise MQTT::ProtocolException, 'Variable byte integer too long' if multiplier > 128 * 128 * 128 * 128
          break if (byte & 0x80).zero?
        end

        [value, bytes_read]
      end

      # Encode a Hash of MQTT 5 properties into a binary string.
      # The returned string starts with the encoded length of the properties block.
      # Accepts property names as symbols (e.g. :session_expiry_interval) or integer IDs.
      #
      # User properties (repeatable) should be passed as an Array of [key, value] pairs:
      #   { user_property: [['key1', 'val1'], ['key2', 'val2']] }
      #
      # Subscription identifiers (repeatable) should be passed as an Array:
      #   { subscription_identifier: [1, 2] }
      def self.encode(properties)
        return encode_variable_byte_int(0) if properties.nil? || properties.empty?

        body = ''.b
        properties.each do |name_or_id, value|
          id = name_or_id.is_a?(Integer) ? name_or_id : NAME_TO_ID[name_or_id.to_sym]
          raise ArgumentError, "Unknown property: #{name_or_id}" if id.nil?

          type, = PROPERTY_MAP[id]

          case type
          when :utf8_string_pair
            # user_property is repeatable — value must be an array of [key, val] pairs
            pairs = value.is_a?(Array) && value.first.is_a?(Array) ? value : [value]
            pairs.each do |k, v|
              body << [id].pack('C')
              body << encode_utf8_string(k.to_s)
              body << encode_utf8_string(v.to_s)
            end
          when :variable_byte_int
            # subscription_identifier is repeatable
            ids = value.is_a?(Array) ? value : [value]
            ids.each do |v|
              body << [id].pack('C')
              body << encode_variable_byte_int(v.to_i)
            end
          else
            body << [id].pack('C')
            body << encode_property_value(type, value)
          end
        end

        encode_variable_byte_int(body.bytesize) + body
      end

      # Decode a properties block from the start of a binary buffer (after slicing off the header).
      # Consumes the property-length prefix and all properties from the buffer (mutates it via slice!).
      # Returns a Hash of symbolic_name => value.
      def self.decode(buffer)
        return {} if buffer.nil? || buffer.empty?

        props_length, header_bytes = decode_variable_byte_int(buffer)
        buffer.slice!(0, header_bytes)

        return {} if props_length.zero?

        props_data = buffer.slice!(0, props_length)
        result = {}

        until props_data.empty?
          id = props_data.slice!(0, 1).unpack1('C')
          entry = PROPERTY_MAP[id]
          raise MQTT::ProtocolException, "Unknown property identifier: 0x%02X" % id if entry.nil?

          type, name = entry

          value = decode_property_value(type, props_data)

          if type == :utf8_string_pair
            result[name] ||= []
            result[name] << value
          elsif type == :variable_byte_int && result.key?(name)
            result[name] = Array(result[name]) << value
          else
            result[name] = value
          end
        end

        result
      end

      # ---- Private helpers ----

      def self.encode_property_value(type, value)
        case type
        when :byte
          [value.to_i].pack('C')
        when :two_byte_int
          [value.to_i].pack('n')
        when :four_byte_int
          [value.to_i].pack('N')
        when :utf8_string
          encode_utf8_string(value.to_s)
        when :binary_data
          data = value.to_s.b
          [data.bytesize].pack('n') + data
        else
          raise ArgumentError, "Unsupported property type: #{type}"
        end
      end
      private_class_method :encode_property_value

      def self.decode_property_value(type, buffer)
        case type
        when :byte
          buffer.slice!(0, 1).unpack1('C')
        when :two_byte_int
          buffer.slice!(0, 2).unpack1('n')
        when :four_byte_int
          buffer.slice!(0, 4).unpack1('N')
        when :variable_byte_int
          value, bytes = decode_variable_byte_int(buffer)
          buffer.slice!(0, bytes)
          value
        when :utf8_string
          len = buffer.slice!(0, 2).unpack1('n')
          buffer.slice!(0, len).force_encoding('UTF-8')
        when :utf8_string_pair
          key_len = buffer.slice!(0, 2).unpack1('n')
          key = buffer.slice!(0, key_len).force_encoding('UTF-8')
          val_len = buffer.slice!(0, 2).unpack1('n')
          val = buffer.slice!(0, val_len).force_encoding('UTF-8')
          [key, val]
        when :binary_data
          len = buffer.slice!(0, 2).unpack1('n')
          buffer.slice!(0, len)
        else
          raise MQTT::ProtocolException, "Unsupported property type: #{type}"
        end
      end
      private_class_method :decode_property_value

      def self.encode_utf8_string(str)
        str = str.to_s.encode('UTF-8').force_encoding('ASCII-8BIT')
        [str.bytesize].pack('n') + str
      end
      private_class_method :encode_utf8_string
    end
  end
end
