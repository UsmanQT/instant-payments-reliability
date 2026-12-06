require "logger"
require "pg"
require "sequel"
require "stripe"

DB = Sequel.connect(ENV["DATABASE_URL"] || abort("need DATABASE_URL"))
DB.extension :pg_json
Stripe.api_key = ENV["STRIPE_API_KEY"] || abort("need STRIPE_API_KEY")

# Added in this repository: stripe-ruby 3.x (upstream) never retried failed
# requests, but stripe-ruby 21 retries up to 2 times by default. Keep the
# upstream behavior so a timed-out charge surfaces to atomic_phase.
Stripe.max_network_retries = 0

# Added in this repository: point the Stripe client at stripe-mock (or another
# Stripe-compatible endpoint) when STRIPE_API_BASE is set. Unset means the real
# Stripe API, as upstream.
Stripe.api_base = ENV["STRIPE_API_BASE"] if ENV["STRIPE_API_BASE"]

# a verbose mode to help with debugging
if ENV["VERBOSE"] == "true"
  DB.loggers << Logger.new($stdout)
  Stripe.log_level = Stripe::LEVEL_INFO
end
