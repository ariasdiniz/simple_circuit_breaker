# frozen_string_literal: true

require_relative 'circuit_errors'

module SimpleCircuitBreaker; end

class SimpleCircuitBreaker::CircuitBreaker
  attr_reader :state

  def initialize(
    min_failures_before_open = 10,
    failures_pct = 0.5,
    window = 30,
    timeout = 30,
    codes_to_ignore = [],
    **customize
  )
    @state = :closed
    @window = window
    @failures_before_open = min_failures_before_open
    @failures_pct = failures_pct
    @ignored_codes = codes_to_ignore
    @registry = []
    @registry_mutex = Mutex.new
    @state_mutex = Mutex.new
    @timeout = timeout
    @last_timeout = nil
    @half_open_error = customize[:half_open_error] || SimpleCircuitBreaker::HalfOpenCircuitError
    @half_open_message = customize[:half_open_message] || 'Circuit is half open and handling another request'
    @open_error = customize[:open_error] || SimpleCircuitBreaker::OpenCircuitError
    @open_message = customize[:open_message] || 'Circuit is open'
  end

  def call(*args)
    return nil unless block_given?
    raise @half_open_error, @half_open_message if check_state == :half_open
    raise @open_error, @open_message if check_state == :open && Time.now - @last_timeout < @timeout

    set_state(state: :half_open) if check_state == :open

    begin
      status, response = yield(*args)

      if status.to_i < 400 || @ignored_codes.include?(status.to_i)
        set_state(state: :closed)
        register_call
        return [status, response]
      end
    rescue StandardError
      status = nil
      response = nil
    end
    register_call(success: false)
    evaluate_state
    [status, response]
  end

  private

  def register_call(success: true)
    @registry_mutex.lock
    @registry << { success: success, tstamp: Time.now }
    @registry_mutex.unlock
  end

  def evaluate_state
    if check_state == :half_open
      set_state(state: :open, update_timeout: true)
      return
    end
    @registry_mutex.lock
    if check_state == :open
      @registry_mutex.unlock
      return
    end

    success_count, len = filter_registry
    should_open = success_count.to_f / len < 1 - @failures_pct && len - success_count > @failures_before_open
    unless should_open
      @registry_mutex.unlock
      return
    end

    set_state(state: :open, update_timeout: true)
    @registry_mutex.unlock
  end

  def check_state
    @state_mutex.lock
    response = @state
    @state_mutex.unlock
    response
  end

  def set_state(state: :closed, update_timeout: false)
    @state_mutex.lock
    @state = state
    @last_timeout = Time.now if update_timeout
    @state_mutex.unlock
  end

  def filter_registry
    now = Time.now
    @registry.filter! { |r| now - r[:tstamp] < @window }
    success_count = @registry.filter { |r| r[:success] }.length
    len = @registry.length
    [success_count, len]
  end
end
