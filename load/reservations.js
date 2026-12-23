import http from "k6/http";
import { check } from "k6";
import { Counter } from "k6/metrics";

// Everyone wants the same product. SALE is one of the sales that load:seed created, such as counter_100000.
const data = JSON.parse(open("/data/seed.json"));
const { sku } = data.sales[__ENV.SALE || "counter_100000"];
const reserved = new Counter("reserved");
const soldOut = new Counter("sold_out");

http.setResponseCallback(http.expectedStatuses(201, 409));

export const options = {
  scenarios: {
    reservations: {
      executor: "constant-arrival-rate",
      rate: Number(__ENV.RATE || 100),
      timeUnit: "1s",
      duration: __ENV.DURATION || "30s",
      preAllocatedVUs: 200,
      maxVUs: 1000,
    },
  },
  thresholds: {
    http_req_duration: ["p(95)<200"],
    checks: ["rate==1"],
    dropped_iterations: ["count==0"],
  },
  summaryTrendStats: ["med", "p(95)", "p(99)", "max"],
};

export default function () {
  const id = `${__VU}-${__ITER}-${Date.now()}`;
  const body = {
    currency: "USD",
    customer_ref: id,
    total: 15000,
    lines: [{ sku, unit_price: 20000, quantity: 1 }],
  };
  const response = http.post(`${__ENV.API_URL}/v1/redemptions`, JSON.stringify(body), {
    headers: { Authorization: `Bearer ${data.key}`, "Content-Type": "application/json", "Idempotency-Key": id },
  });
  check(response, {
    "reserved or sold out": (r) => r.status === 201 || (r.status === 409 && r.json("code") === "sold_out"),
  });
  if (response.status === 201) reserved.add(1);
  if (response.status === 409) soldOut.add(1);
}
