# frozen_string_literal: true

module MinimalistCircuitBreaker; end

class MinimalistCircuitBreaker::OpenCircuitError < StandardError
end

class MinimalistCircuitBreaker::HalfOpenCircuitError < StandardError
end
