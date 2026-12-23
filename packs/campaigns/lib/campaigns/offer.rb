module Campaigns
  class Offer < ActiveRecord::Base
    # A new kind of discount is a class in Pricing, a line here and a value of the column.
    DISCOUNTS = {
      "percent" => ->(offer) { Pricing::PercentOff.new(bps: offer[:percent_bps]) },
      "amount_off" => ->(offer) { Pricing::AmountOff.new(amount: offer[:amount_off]) },
      "buy_x_pay_y" => ->(offer) { Pricing::BuyXPayY.new(buy: offer[:buy_quantity], pay: offer[:pay_quantity]) },
      "flash_price" => ->(offer) { Pricing::FlashPrice.new(price: offer[:price]) }
    }.freeze
  end
end
