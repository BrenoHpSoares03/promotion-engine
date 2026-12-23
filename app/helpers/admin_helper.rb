module AdminHelper
  REASONS = {
    "better_offer" => "another offer takes more off", "no_effect" => "takes nothing off this cart",
    "minimum_not_reached" => "the cart is below its minimum", "not_running" => "its campaign is not running",
    "unknown" => "this store has no such coupon"
  }.freeze
  LIMITS = {
    "uses" => "Uses", "budget" => "Budget", "units" => "Units"
  }.freeze

  def money(amount, currency) = MoneyText.format(amount, currency)
  def reason(code) = REASONS.fetch(code.to_s)

  # What the newest version that matters says about the campaign.
  def campaign_status(campaign)
    published = campaign.versions.find { it.status == "published" }
    return campaign.versions.any? { it.status == "retired" } ? "Ended" : "Draft" unless published
    return "Scheduled" if published.starts_at.future?

    published.ends_at.past? ? "Ended" : "Running"
  end

  def offer_text(offer, currency)
    target = offer.sku || (offer.category ? "everything in #{offer.category}" : "the cart, with a coupon")
    minimum = " from #{money(offer.min_subtotal, currency)}" if offer.min_subtotal.positive?
    case offer.kind
    when "percent"
      "#{number_with_precision(offer.percent_bps / 100.0, strip_insignificant_zeros: true)}% off #{target}#{minimum}"
    when "amount_off" then "#{money(offer.amount_off, currency)} off #{"each unit of " if offer.sku}#{target}#{minimum}"
    when "buy_x_pay_y" then "Buy #{offer.buy_quantity} of #{target}, pay for #{offer.pay_quantity}"
    when "flash_price" then "#{target} at #{money(offer.price, currency)}"
    end
  end

  def limit_amount(limit, amount, currency) = limit.kind == "budget" ? money(amount, currency) : number_with_delimiter(amount)

  # One bar for each of the last 60 minutes, as [minutes ago, reservations].
  def last_hour(report)
    by_minute = report[:minutes].to_h { [ it[:minute], it[:reserved] ] }
    now = Time.current.beginning_of_minute
    59.downto(0).map { |ago| [ ago, by_minute.fetch(now - ago.minutes, 0) ] }
  end
end
