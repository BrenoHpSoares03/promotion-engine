module Admin
  # Prices a cart as the API would, without reserving anything.
  class SimulationsController < BaseController
    def show
      @form = SimulationForm.new(params.fetch(:simulation, {}).permit(*SimulationForm::FIELDS, lines: %i[sku category price quantity]).to_h)
      @quote = @form.quote if params[:simulation]
    end
  end
end
