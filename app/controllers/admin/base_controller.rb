module Admin
  # The user and the password come from the environment. Without them, nobody gets in.
  class BaseController < ActionController::Base
    layout "admin"
    before_action :log_in

    rescue_from(ActiveRecord::RecordNotFound) { render "admin/message", status: :not_found, locals: { text: "This campaign does not exist." } }
    rescue_from(*DatabaseOutage::ERRORS) do
      render "admin/message", status: :service_unavailable, locals: { text: "The database is not answering. Try again in a moment." }
    end

    private

    def log_in
      user, password = ENV.values_at("ADMIN_USER", "ADMIN_PASSWORD")
      return render(plain: "Set ADMIN_USER and ADMIN_PASSWORD to use this screen", status: :forbidden) if password.blank?

      authenticate_or_request_with_http_basic("promotion-engine") do |given_user, given_password|
        # Both are always compared, so the time does not tell which one was wrong.
        ActiveSupport::SecurityUtils.secure_compare(given_user, user.to_s) &
          ActiveSupport::SecurityUtils.secure_compare(given_password, password)
      end
    end
  end
end
