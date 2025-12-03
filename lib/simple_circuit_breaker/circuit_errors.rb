# frozen_string_literal: true

module SimpleCircuitBreaker; end

class SimpleCircuitBreaker::OpenCircuitError < StandardError
end

class SimpleCircuitBreaker::HalfOpenCircuitError < StandardError
end
