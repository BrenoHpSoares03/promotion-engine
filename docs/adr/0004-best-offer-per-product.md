# 4. The best offer for each product

**Status:** accepted

## Context

A cart can match many offers. Trying every combination grows exponentially with the number of products.

## Decision

Each product gets at most one offer, the one that takes the most off. Then at most one coupon applies to the whole cart.

That is always the lowest total. The total after a coupon never goes up when the subtotal goes down, so making each
product as cheap as possible also makes the cart as cheap as possible. Two rules keep this true:

- A coupon is a percentage or a fixed amount. A percentage is at most 100%, and its fraction of a cent is dropped.
- A coupon's minimum is compared with the full price, not with the price after the offers.

The id of the offer decides a tie, and products are sorted, so the same cart always gets the same answer.

## Consequences

- The time grows with the offers that match the cart, not with their combinations.
- Offers that need two different products, such as a shirt with trousers, do not fit. They would need another search.
- The customer cannot choose to keep an offer for later. The best one is always used.
- The calculation does not know how many units are left. The reservation checks that, and refuses the whole cart if an
  offer ran out.
