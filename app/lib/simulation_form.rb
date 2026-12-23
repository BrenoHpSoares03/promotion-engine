class SimulationForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  FIELDS = %i[store_id currency coupon].freeze
  Line = Struct.new(:sku, :category, :price, :quantity, keyword_init: true)
  LINES = 4

  attribute :store_id, :string
  attribute :currency, :string, default: "USD"
  attribute :coupon, :string
  attr_writer :lines

  # Always the same number of rows, with the empty ones last.
  def lines
    filled = (@lines || {}).values.map { Line.new(**it.symbolize_keys) }.select { it.sku.present? }
    filled + Array.new([ LINES - filled.size, 0 ].max) { Line.new }
  end

  def quote
    body = cart
    problems = ApiContract.errors("Cart", body.as_json)
    problems.each { errors.add(:base, "#{it[:pointer]}: #{it[:detail]}") }
    return if problems.any?

    price(body)
  rescue ApiErrors::Invalid => invalid
    invalid.errors.each { errors.add(:base, it[:detail]) }
    nil
  rescue Campaigns::CouponLookup::TooManyGuesses
    errors.add(:base, "too many unknown coupons, try again in a few minutes")
    nil
  end

  private

  def price(body)
    # Its own customer, so that trying coupons here blocks nobody.
    lookup = Campaigns::CouponLookup.call(store_id:, code: body[:coupon], customer_ref: "simulator")
    cart = CartInput.build(body)
    running = Campaigns::Running.for_cart(store_id, currency, cart, coupon: lookup[:coupon])
    Campaigns::CartQuote.new(cart, running:, currency:, **lookup).as_json
  end

  def cart
    rows = lines.select { it.sku.present? }.map do |line|
      { sku: line.sku, category: line.category.presence, unit_price: MoneyText.parse(line.price, currency) || line.price,
        quantity: Integer(line.quantity.to_s, 10, exception: false) || line.quantity }.compact
    end
    { currency:, coupon: coupon.presence, customer_ref: "simulator", lines: rows }.compact
  end
end
