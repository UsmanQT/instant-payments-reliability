# Added in this repository. Check for docs/ARCHITECTURE.md, finding F2.
#
# Sends one ride request while the Stripe API is unreachable, then repeats it
# with the same idempotency key, and prints what the API stored.
#
# Run from lab/baseline/ (up.rb seeds the user first):
#   docker compose run --rm --build setup sh -c "bundle exec ruby up.rb && bundle exec ruby scripts/checks/stripe_network_error.rb"
#
# Adds one idempotency key and one ride to the development database.

require "rack/mock"
require "securerandom"

require_relative "../../api"

# Nothing listens on port 9, so Stripe::Charge.create raises
# Stripe::APIConnectionError, the same class stripe-ruby raises on a read
# timeout (Net::ReadTimeout), when the charge may already have been made.
Stripe.api_base = "http://127.0.0.1:9"

user = User.first(email: "user@example.com") || abort("run up.rb first")
key_val = "check-#{SecureRandom.hex(10)}"

send_request = lambda do
  Rack::MockRequest.new(API).post(
    "/rides",
    "HTTP_AUTHORIZATION"   => user.email,
    "HTTP_IDEMPOTENCY_KEY" => key_val,
    "REMOTE_ADDR"          => "127.0.0.1",
    params: { origin_lat: 0, origin_lon: 0, target_lat: 0, target_lon: 0 }
  )
end

first = send_request.call
puts "first request: #{first.status} #{first.body}"
key = IdempotencyKey.first(idempotency_key: key_val) ||
  abort("no idempotency key was stored; the request failed before reaching Stripe")
ride = Ride.first(idempotency_key_id: key.id) ||
  abort("no ride was stored; the request failed before reaching Stripe")
puts "stored key:    recovery_point=#{key.recovery_point} response_code=#{key.response_code}"
puts "ride:          id=#{ride.id} stripe_charge_id=#{ride.stripe_charge_id.inspect}"

retry_res = send_request.call
puts "same key again: #{retry_res.status} #{retry_res.body}"
puts "APIConnectionError is a StripeError: #{Stripe::APIConnectionError < Stripe::StripeError}"
