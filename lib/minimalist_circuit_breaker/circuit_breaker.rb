# frozen_string_literal: true

require_relative 'circuit_errors'

module MinimalistCircuitBreaker; end

# A thread-safe implementation of the Circuit Breaker pattern.
#
# This class protects your system from cascading failures by wrapping external service calls.
# It monitors the success/failure rates of these calls and temporarily stops execution ("opens the circuit")
# when the failure rate exceeds a configured threshold.
#
# The circuit breaker cycles through three states:
# * **:closed** - Normal operation. Requests are executed.
# * **:open** - Failure threshold reached. Requests raise {OpenCircuitError} immediately without execution.
# * **:half_open** - Timeout period elapsed. A single "test" request is allowed through.
#   * If successful, the circuit returns to **:closed**.
#   * If it fails, the circuit returns to **:open**.
#
# @example Basic Usage
#   cb = MinimalistCircuitBreaker::CircuitBreaker.new(
#     min_failures_before_open: 5,
#     failures_pct: 0.5,
#     timeout: 60
#   )
#
#   result = cb.call do
#     Net::HTTP.get(URI('http://example.com'))
#   end
#
class MinimalistCircuitBreaker::CircuitBreaker
  # @return [Symbol] The current state of the circuit breaker (:closed, :open, or :half_open).
  attr_reader :state

  # Initializes a new CircuitBreaker instance.
  #
  # @param min_failures_before_open [Integer] The minimum number of failed requests required before the circuit can trip.
  #   This prevents the circuit from opening on a single failure if the volume is low. Default is 10.
  # @param failures_pct [Float] The failure rate threshold (0.0 to 1.0) required to trip the circuit.
  #   For example, 0.5 means 50% failures. Default is 0.5.
  # @param time_window [Integer] The rolling time window in seconds. Failures older than this window
  #   are discarded from the statistics calculation. Default is 30 seconds.
  # @param timeout [Integer] The duration in seconds the circuit remains **:open** before transitioning
  #   to **:half_open** to test the connection. Default is 30 seconds.
  # @param codes_to_ignore [Array<Integer>] A list of HTTP status codes (or integer return values)
  #   that should be treated as successes (e.g., 404 Not Found might be a valid business result).
  # @param customize [Hash] specific error classes and messages.
  # @option customize [Class] :half_open_error The exception class to raise when the circuit is half-open.
  # @option customize [String] :half_open_message The error message for half-open exceptions.
  # @option customize [Class] :open_error The exception class to raise when the circuit is open.
  # @option customize [String] :open_message The error message for open exceptions.
  # @option customize [Integer] :window_size The maximum number of request results to keep in the registry
  #   before dropping the oldest (Sliding Window size). Default is 50.
  def initialize(
    min_failures_before_open: 10,
    failures_pct: 0.5,
    time_window: 30,
    timeout: 30,
    codes_to_ignore: [],
    **customize
  )
    @state = :closed
    @time_window = time_window
    @failures_before_open = min_failures_before_open
    @failures_pct = failures_pct
    @ignored_codes = codes_to_ignore
    @registry = []
    @state_mutex = Mutex.new
    @timeout = timeout
    @last_timeout = Time.now
    @half_open_error = customize[:half_open_error] || MinimalistCircuitBreaker::HalfOpenCircuitError
    @half_open_message = customize[:half_open_message] || 'Circuit is half open and handling another request'
    @open_error = customize[:open_error] || MinimalistCircuitBreaker::OpenCircuitError
    @open_message = customize[:open_message] || 'Circuit is open'
    @window_size = customize[:window_size] || 50
  end

  # Executes the provided block within the protection of the circuit breaker.
  #
  # If the circuit is **:closed**, the block is executed.
  # If the circuit is **:open**, an {OpenCircuitError} is raised immediately.
  # If the circuit is **:half_open**, only one thread is allowed to execute the block as a test probe.
  #
  # The method captures exceptions raised within the block to update the internal circuit health metrics,
  # then re-raises the original exception to the caller.
  #
  # @yieldparam args [Array] Any arguments passed to #call are forwarded to the block.
  # @yieldreturn [Array<Integer, Object>] The block is expected to return a tuple of `[status, response]`,
  #   where `status` is an Integer (e.g., HTTP status code) used to determine success/failure.
  #
  # @return [Array<Integer, Object>] The result returned by the block.
  #
  # @raise [MinimalistCircuitBreaker::OpenCircuitError] If the circuit is currently open.
  # @raise [MinimalistCircuitBreaker::HalfOpenCircuitError] If the circuit is half-open and handling another request.
  # @raise [StandardError] Re-raises any exception that occurs during the block execution.
  def call(*args)
    return nil unless block_given?

    call_status_check

    begin
      status, response = yield(*args)
    rescue StandardError => e
      execution_error = e
      status = nil
      response = nil
    ensure
      update_state(status)
    end

    raise execution_error if execution_error

    [status, response]
  end

  private

  def call_status_check
    @state_mutex.synchronize do
      raise @half_open_error, @half_open_message if check_state == :half_open
      raise @open_error, @open_message if check_state == :open && Time.now - check_last_timeout < @timeout

      set_state(state: :half_open) if check_state == :open
    end
  end

  def update_state(status)
    @state_mutex.synchronize do
      if (!status.nil? && status.to_i < 400) || @ignored_codes.include?(status.to_i)
        set_state(state: :closed) if Time.now - check_last_timeout >= @timeout
        register_call
      else
        register_call(success: false)
        evaluate_state
      end
    end
  end

  def register_call(success: true)
    @registry.push({ success: success, tstamp: Time.now })
    @registry.shift if @registry.length > @window_size
  end

  def evaluate_state
    if check_state == :half_open
      set_state(state: :open, update_timeout: true)
      return
    end
    return if check_state == :open

    success_count, len = filter_registry
    should_open = success_count.to_f / len < 1 - @failures_pct && len - success_count > @failures_before_open
    return unless should_open

    set_state(state: :open, update_timeout: true)
  end

  def check_last_timeout = @last_timeout

  def check_state = @state

  def set_state(state: :closed, update_timeout: false)
    @state = state
    @last_timeout = Time.now if update_timeout
  end

  def filter_registry
    now = Time.now
    @registry.filter! { |r| now - r[:tstamp] < @time_window }
    success_count = @registry.filter { |r| r[:success] }.length
    len = @registry.length
    [success_count, len]
  end
end
