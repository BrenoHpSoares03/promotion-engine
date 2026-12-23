class ApplicationController < ActionController::API
  include ApiErrors

  # The body is checked exactly as it arrived.
  wrap_parameters false

  before_action { Current.request_id = request.request_id }
  before_action :authenticate

  private

  attr_reader :store_id

  def authenticate
    api_key = request.authorization.to_s[/\ABearer (\S+)\z/, 1]
    @store_id = Campaigns::Store.id_for_key(api_key) if api_key
    Current.store_id = store_id
    problem(401, "unauthorized", "Send the store's key as a bearer token") unless store_id
  end

  # The body, after checking it against docs/openapi.yml.
  def input(schema)
    body = request.request_parameters
    errors = ApiContract.errors(schema, body)
    raise ApiErrors::Invalid.new(errors) if errors.any?

    body.deep_symbolize_keys
  end
end
