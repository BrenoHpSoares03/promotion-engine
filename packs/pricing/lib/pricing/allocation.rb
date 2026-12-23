module Pricing
  module Allocation
    # Splits an amount in proportion to the weights without losing a cent. The cents left by the rounding go to the
    # parts that lost most to it. No part is larger than its weight, if the amount is not larger than all of them.
    def self.split(amount, weights)
      total = weights.sum
      return weights.map { 0 } if total.zero?

      parts, lost = weights.map { |weight| (amount * weight).divmod(total) }.transpose
      by_loss = lost.each_index.sort_by { |index| [ -lost[index], index ] }
      by_loss.first(amount - parts.sum).each { |index| parts[index] += 1 }
      parts
    end
  end
end
