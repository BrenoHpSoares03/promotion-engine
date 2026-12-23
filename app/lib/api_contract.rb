# The requests are checked against the published documentation, so the two cannot disagree.
module ApiContract
  DOCUMENT = JSONSchemer.openapi(YAML.safe_load_file(Rails.root.join("docs/openapi.yml")))
  SCHEMAS = Concurrent::Map.new { |map, name| map[name] = DOCUMENT.schema(name) }

  # Only the first ones, because one mistake can repeat in every line.
  def self.errors(name, body)
    SCHEMAS[name].validate(body).first(5).map { { pointer: it["data_pointer"], detail: it["error"] } }
  end
end
