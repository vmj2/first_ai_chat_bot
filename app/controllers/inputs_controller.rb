class InputsController < ApplicationController
  before_action :no_store

  def index
    @reports_by_year = current_user.inputs
                                   .includes(:outputs)
                                   .order(created_at: :desc, id: :desc)
                                   .group_by(&:tax_year)
  end

  def new
    @input = Input.new
  end

  def create
    if request.media_type == "application/json" && request.request_parameters.key?("projection")
      data = request.request_parameters.fetch("projection")
      input = ProjectionReport.call(user: current_user, data: data)
      return render json: { url: input_path(input) }, status: :created
    end

    @input = current_user.inputs.new(input_params)
    if GenerateTaxReport.call(@input)
      redirect_to input_path(@input)
    else
      render :new, status: :unprocessable_entity
    end
  rescue ProjectionReport::Invalid => error
    render json: { error: error.message }, status: :unprocessable_entity
  end

  def show
    @input = current_user.inputs.find(params[:id])
    @output = @input.outputs.last
  end

  def destroy
    input = current_user.inputs.find(params[:id])
    input.with_lock { input.destroy! }
    redirect_to inputs_path, status: :see_other, notice: "Se eliminó el reporte ##{input.id}."
  end

  private

  def input_params
    params.require(:input).permit(:annual_taxable_income_clp, :annual_tax_withheld_clp)
  end
end
