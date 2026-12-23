require_relative "pricing_helper"

RSpec.describe "Discounts" do
  {
    "a percentage of the line" => [ -> { percent(2000) }, 5000, 2, 2000 ],
    "a percentage, without the fraction of a cent" => [ -> { percent(1250) }, 999, 1, 124 ],
    "a percentage rounded once for the line, not for each unit" => [ -> { percent(1000) }, 15, 2, 3 ],
    "the whole price" => [ -> { percent(10_000) }, 999, 3, 2997 ],
    "an amount from each unit" => [ -> { amount(1500) }, 5000, 2, 3000 ],
    "no more than the price" => [ -> { amount(1500) }, 1000, 2, 2000 ],
    "one unit in each group of three" => [ -> { buy_pay(3, 2) }, 1000, 7, 2000 ],
    "nothing for an incomplete group" => [ -> { buy_pay(3, 2) }, 1000, 2, 0 ],
    "the difference to a flash price" => [ -> { flash(15_000) }, 20_000, 2, 10_000 ],
    "nothing when the regular price is already lower" => [ -> { flash(15_000) }, 12_000, 1, 0 ]
  }.each do |description, (discount, unit_price, quantity, expected)|
    it "take #{description}" do
      expect(instance_exec(&discount).discount_on(unit_price, quantity)).to eq(expected)
    end
  end

  {
    "a float as a price" => -> { line("mug", 9.99) },
    "a negative price" => -> { line("mug", -1) },
    "a quantity of zero" => -> { line("mug", 100, 0) },
    "more than 100%" => -> { percent(10_001) },
    "0%" => -> { percent(0) },
    "an amount of zero" => -> { amount(0) },
    "a group that pays for every unit" => -> { buy_pay(3, 3) },
    "a group that pays for no unit" => -> { buy_pay(3, 0) },
    "a negative flash price" => -> { flash(-1) },
    "a negative minimum" => -> { coupon(percent(1000), min_subtotal: -1) },
    "an offer for nothing" => -> { offer("a", percent(1000)) },
    "an offer for a product and a category" => -> { offer("a", percent(1000), sku: "mug", category: "home") },
    "the same product in two lines" => -> { quote([ line("mug", 100), line("mug", 100) ]) }
  }.each do |description, invalid|
    it "refuse #{description}" do
      expect { instance_exec(&invalid) }.to raise_error(ArgumentError)
    end
  end
end
