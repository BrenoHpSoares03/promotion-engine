module V1
  class RedemptionsController < ApplicationController
    def show = render(json: Redemptions::Redemption.find_by!(store_id:, id: params[:id]))

    def create
      idempotency_key = request.headers["Idempotency-Key"].to_s
      unless idempotency_key.length.between?(1, 200)
        return problem(400, "idempotency_key_required", "Send an Idempotency-Key of up to 200 characters")
      end

      body = input("NewRedemption")
      result = Redemptions::Reserve.new(
        store_id:, idempotency_key:, cart: CartInput.build(body), **body.except(:lines)
      ).call
      response.set_header("Idempotent-Replayed", "true") if result.replayed
      render json: result.redemption, status: result.replayed ? :ok : :created
    end

    def confirm = render(json: settle.confirm)
    def release = render(json: settle.release)

    private

    def settle = Redemptions::Settle.new(store_id, params[:id])
  end
end
