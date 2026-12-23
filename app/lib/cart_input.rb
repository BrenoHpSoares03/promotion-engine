module CartInput
  def self.build(body)
    Pricing::Cart.new(body[:lines].map { Pricing::Cart::Line.new(**it) })
  rescue ArgumentError => error
    raise ApiErrors::Invalid.new([ { pointer: "/lines", detail: error.message } ])
  end
end
