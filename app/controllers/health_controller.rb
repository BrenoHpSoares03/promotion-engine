# Live means that the process runs. Ready means that it can also reserve, which needs PostgreSQL.
class HealthController < ActionController::API
  def ready
    ActiveRecord::Base.connection.select_value("SELECT 1")
    head :ok
  rescue *DatabaseOutage::ERRORS
    head :service_unavailable
  end
end
