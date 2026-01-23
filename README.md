# MinimalistCircuitBreaker

A lightweight, thread-safe implementation of the Circuit Breaker pattern for Ruby.

`MinimalistCircuitBreaker` protects your system from cascading failures by wrapping external service calls (like HTTP requests or database queries). It monitors success/failure rates and temporarily "opens the circuit" (blocking execution) when failures exceed a configured threshold, allowing the failing service time to recover.

## Installation

Install the gem and add to the application's Gemfile by executing:

```bash
bundle add minimalist_circuit_breaker
```

If bundler is not being used to manage dependencies, install the gem by executing:

```bash
gem install minimalist_circuit_breaker
```

## Usage

### Basic Usage

Instantiate the circuit breaker and wrap your risky calls inside the `call` block. The block *must* return a `[status, result]` tuple, where `status` is an Integer (like an HTTP status code) or `nil`.

```ruby
require 'minimalist_circuit_breaker'
require 'net/http'

# 1. Initialize with default settings
cb = MinimalistCircuitBreaker::CircuitBreaker.new

# 2. Wrap your external calls
begin
  status, body = cb.call do
    # Perform your external request here
    response = Net::HTTP.get_response(URI('http://localhost:8080'))
    
    # Return [Integer Status, Object Result]
    [response.code.to_i, response.body] 
  end
  
  puts "Success: #{status}"

rescue MinimalistCircuitBreaker::OpenCircuitError
  # Circuit is open; fallback logic goes here
  puts "Service unavailable (Circuit Open)"
rescue MinimalistCircuitBreaker::HalfOpenCircuitError
  # Circuit is testing the connection; handle gracefully
  puts "Service unavailable (Throttled)"
end
```

### Configuration

You can customize the failure thresholds, timeouts, and ignored errors when initializing the breaker.

```ruby
cb = MinimalistCircuitBreaker::CircuitBreaker.new(
  min_failures_before_open: 5,   # Minimum failures before checking percentage (default: 10)
  failures_pct: 0.2,             # Open if > 20% fail (default: 0.5)
  time_window: 60,               # Rolling stats window in seconds (default: 30)
  timeout: 10,                   # Seconds to wait before testing Half-Open (default: 30)
  codes_to_ignore: [404, 422],   # Treat these HTTP codes as "Success"
  window_size: 100               # Max requests to keep in memory (default: 50)
)
```

### Custom Error Messages

You can override the default exceptions and messages. This is useful if you want to integrate with your application's specific error handling classes.

```ruby
cb = MinimalistCircuitBreaker::CircuitBreaker.new(
  open_error: MyCustomError,
  open_message: "External payment gateway is down",
  half_open_error: MyCustomError,
  half_open_message: "Gateway is recovering, please wait"
)

```

### How it Works

1. **Closed State:** Requests flow normally. Successes and failures are recorded in a sliding window.
2. **Open State:** If the failure rate exceeds `failures_pct` (and `min_failures_before_open` is met), the circuit opens. All subsequent calls immediately raise `MinimalistCircuitBreaker::OpenCircuitError` without executing the block.
3. **Half-Open State:** After `timeout` seconds, the circuit transitions to Half-Open. It allows **one** request to pass through:
* **Success:** Circuit closes and resets stats.
* **Failure:** Circuit opens again and resets the timeout timer.

### Thread Safety

This gem is thread-safe.

* **I/O is Non-Blocking:** The potentially slow block execution happens *outside* the mutex lock. Multiple threads can make HTTP requests simultaneously.
* **State is Consistent:** State transitions and registry updates are strictly synchronized.

## Development

After checking out the repo, run `bin/setup` to install dependencies. Then, run `rake test` to run the tests. You can also run `bin/console` for an interactive prompt that will allow you to experiment.

To install this gem onto your local machine, run `bundle exec rake install`. To release a new version, update the version number in `version.rb`, and then run `bundle exec rake release`, which will create a git tag for the version, push git commits and the created tag, and push the `.gem` file to [rubygems.org](https://rubygems.org).

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/ariasdiniz/minimalist_circuit_breaker. This project is intended to be a safe, welcoming space for collaboration, and contributors are expected to adhere to the [code of conduct](https://github.com/ariasdiniz/minimalist_circuit_breaker/blob/main/CODE_OF_CONDUCT.md).

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).

## Code of Conduct

Everyone interacting in the MinimalistCircuitBreaker project's codebases, issue trackers, chat rooms and mailing lists is expected to follow the [code of conduct](https://github.com/ariasdiniz/minimalist_circuit_breaker/blob/main/CODE_OF_CONDUCT.md).
