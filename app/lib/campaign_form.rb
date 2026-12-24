# Turns the fields of the screen into the body that the API accepts, so both follow the same rules.
class CampaignForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  KINDS = {
    "percent" => "Percentage off", "amount_off" => "Amount off each unit", "buy_x_pay_y" => "Buy some, pay for fewer",
    "flash_price" => "Flash price"
  }.freeze
  FIELDS = %i[store_id name currency starts_at ends_at kind sku category min_subtotal percent amount_off buy_quantity
              pay_quantity price uses units budget max_uses_per_customer coupon].freeze

  FIELDS.each { attribute it, :string }
  attribute :currency, :string, default: "USD"
  attribute :kind, :string, default: "percent"
  attribute :starts_at, :string, default: -> { Time.current.strftime("%Y-%m-%dT%H:%M") }
  attribute :ends_at, :string, default: -> { 7.days.from_now.strftime("%Y-%m-%dT%H:%M") }

  # Returns the campaign, or nil with the reasons in errors.
  def save
    errors.add(:store_id, "has to be chosen") unless Campaigns::Store.exists?(id: store_id)
    errors.add(:coupon, "is needed when the offer is for the whole cart") if coupon.blank? && sku.blank? && category.blank?
    errors.add(:coupon, "is only for an offer for the whole cart") if coupon.present? && (sku.present? || category.present?)
    ApiContract.errors("NewCampaign", body.as_json).each { errors.add(:base, "#{it[:pointer]}: #{it[:detail]}") } if errors.empty?
    if errors.empty? && coupon.present?
      ApiContract.errors("NewCoupon", coupon_body.as_json).each { errors.add(:coupon, it[:detail]) }
    end
    return if errors.any?

    create
  end

  private

  def create
    Campaigns::Campaign.transaction do
      campaign = Campaigns::Campaign.draft!(store_id:, **body.deep_symbolize_keys)
      campaign.coupons.create!(store_id:, **coupon_body) if coupon.present?
      campaign
    end
  rescue ActiveRecord::StatementInvalid => error
    raise unless [ PG::CheckViolation, PG::UniqueViolation ].include?(error.cause.class)

    constraint = error.cause.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
    errors.add(:base, ApiErrors::BROKEN_RULES[constraint] || "the store already has a coupon with this code")
    nil
  end

  def body
    @body ||= {
      name:, currency:, max_uses_per_customer: whole(max_uses_per_customer),
      limits: { uses: whole(uses), budget: money(budget), units: units_limit }.compact.presence,
      version: { starts_at: time(starts_at), ends_at: time(ends_at), offers: [ offer ] }
    }.compact
  end

  def coupon_body = { code: coupon.strip.upcase, single_use: false }

  def offer
    values = case kind
    when "percent" then { percent_bps: MoneyText.parse(percent, "%") || percent }
    when "amount_off" then { amount_off: money(amount_off) }
    when "buy_x_pay_y" then { buy_quantity: whole(buy_quantity), pay_quantity: whole(pay_quantity) }
    when "flash_price" then { price: money(price) }
    else {}
    end
    { kind:, sku: sku.presence, category: category.presence, min_subtotal: money(min_subtotal), **values }.compact
  end

  def units_limit = ([ { sku:, max: whole(units) } ] if units.present?)

  # What cannot be converted stays as text, and the contract refuses it.
  def whole(text) = text.present? ? Integer(text, 10, exception: false) || text : nil
  def money(text) = text.present? ? MoneyText.parse(text, currency) || text : nil
  def time(text) = Time.zone.parse(text.to_s)&.iso8601 || text
end
