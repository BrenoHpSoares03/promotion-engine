import http from "k6/http";
import { check } from "k6";

// Requests arrive at a fixed rate, as customers do. With a fixed number of clients instead, a slow system would receive
// fewer requests and look better than it is.
const data = JSON.parse(open("/data/seed.json"));

export const options = {
  scenarios: {
    quotes: {
      executor: "constant-arrival-rate",
      rate: Number(__ENV.RATE || 300),
      timeUnit: "1s",
      duration: __ENV.DURATION || "30s",
      preAllocatedVUs: 100,
      maxVUs: 500,
    },
  },
  thresholds: {
    http_req_duration: ["p(95)<50"],
    checks: ["rate==1"],
    dropped_iterations: ["count==0"],
  },
  summaryTrendStats: ["med", "p(95)", "p(99)", "max"],
};

export default function () {
  const lines = Array.from({ length: 5 }, (_, index) => ({
    sku: `product-${(index * 200 + Math.floor(Math.random() * 200)) % 1000}`,
    unit_price: 5000,
    quantity: 2,
  }));
  const response = http.post(`${__ENV.API_URL}/v1/quotes`, JSON.stringify({ currency: "USD", lines }), {
    headers: { Authorization: `Bearer ${data.key}`, "Content-Type": "application/json" },
  });
  check(response, { "has a discount": (r) => r.status === 200 && r.json("discount") > 0 && !r.json("estimate") });
}
