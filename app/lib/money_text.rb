# Between the amounts that people read and the whole numbers that the system uses.
module MoneyText
  # Every other currency has two decimal places.
  PLACES = { "JPY" => 0, "KRW" => 0, "CLP" => 0, "PYG" => 0, "KWD" => 3, "BHD" => 3, "JOD" => 3 }.freeze

  def self.places(currency) = PLACES.fetch(currency, 2)

  def self.format(amount, currency)
    ActiveSupport::NumberHelper.number_to_currency(amount.to_d / 10**places(currency), unit: currency, format: "%u %n",
                                                   precision: places(currency), negative_format: "-%u %n")
  end

  # Returns nil if it is not an amount, or has too many decimal places.
  def self.parse(text, currency)
    amount = BigDecimal(text.to_s.strip) * 10**places(currency)
    amount.to_i if amount.finite? && amount.frac.zero?
  rescue ArgumentError
    nil
  end
end
