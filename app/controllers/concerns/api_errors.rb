# Every error is a problem document (RFC 9457), with a code for programs and a text for people.
module ApiErrors
  extend ActiveSupport::Concern

  class Invalid < StandardError
    attr_reader :errors

    def initialize(errors)
      @errors = errors
      super("The request does not follow the contract")
    end
  end

  # The rules that compare two values live in the database. Here they only get a readable text.
  BROKEN_RULES = {
    "campaign_versions_period" => "ends_at must be after starts_at",
    "offers_one_for_the_cart" => "a version can have only one offer for the whole cart",
    "offers_pay_less_than_bought" => "pay_quantity must be less than buy_quantity",
    "offers_minimum_is_for_carts" => "min_subtotal is only for an offer for the whole cart",
    "limits_one_of_each" => "each product can have only one limit of units"
  }.freeze

  ROWS_LIMIT = "with the strategy rows, a campaign can have up to 100,000 units"

  included do
    rescue_from(Invalid) { problem(422, "invalid_request", it.message, errors: it.errors) }
    rescue_from(ActiveRecord::StatementInvalid) do |error|
      constraint = error.cause.result&.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME) if error.cause.is_a?(PG::Error)
      detail = BROKEN_RULES[constraint] or raise error
      problem(422, "invalid_request", "The request breaks a rule", errors: [ { pointer: "", detail: } ])
    end
    rescue_from(Campaigns::TooManyRows) do
      problem(422, "invalid_request", "The request breaks a rule", errors: [ { pointer: "/limits/units", detail: ROWS_LIMIT } ])
    end
    rescue_from(Campaigns::NoCartOffer) do
      problem(409, "no_cart_offer", "A coupon gives the offer for the whole cart, and this campaign has none")
    end
    rescue_from(ActionDispatch::Http::Parameters::ParseError) { problem(400, "invalid_json", "The body is not valid JSON") }
    rescue_from(ActiveRecord::RecordNotFound) { problem(404, "not_found", "There is nothing with this id") }
    rescue_from(Redemptions::Refused) do |refused|
      status = refused.code == :idempotency_key_reused ? 422 : 409
      problem(status, refused.code, refused.message, **refused.details)
    end
    rescue_from(Campaigns::CouponLookup::TooManyGuesses) do
      problem(429, "too_many_coupon_attempts", "This customer tried too many unknown coupons. Try again in a few minutes")
    end
    rescue_from(*DatabaseOutage::ERRORS) do
      response.set_header("Retry-After", "1")
      problem(503, "unavailable", "Try again with the same Idempotency-Key")
    end
  end

  private

  def problem(status, code, detail, **extra)
    Metrics::PROBLEMS.increment(labels: { code: })
    title = Rack::Utils::HTTP_STATUS_CODES.fetch(status)
    render json: { title:, status:, code:, detail:, **extra }, status:, content_type: "application/problem+json"
  end
end
