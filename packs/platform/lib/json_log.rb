# One JSON object in each line, so that a log system can search it by field.
class JsonLog < Logger::Formatter
  def call(severity, time, _program, message)
    fields = message.is_a?(Hash) ? message : { message: message.is_a?(String) ? message : msg2str(message) }
    { time: time.utc.iso8601(3), level: severity.downcase, request_id: Current.request_id, **fields }.compact.to_json << "\n"
  end
end
