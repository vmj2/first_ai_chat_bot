class InputsController < ApplicationController
  def index
    @reports_by_year = current_user.inputs
                                   .includes(:outputs, :chats)
                                   .order(created_at: :desc)
                                   .group_by(&:tax_year)
  end

  def new
    @input = Input.new
  end

  def create
    @input = current_user.inputs.new(input_params)
    @input.tax_year = TaxCalculator::TAX_YEAR
    if @input.save
      create_output
      redirect_to input_path(@input)
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @input = current_user.inputs.find(params[:id])
    @output = @input.outputs.last
    @chats = Chat.joins(:input)
                 .where(inputs: { user_id: current_user.id, tax_year: @input.tax_year })
                 .order(created_at: :desc)
  end

  private

  def input_params
    params.require(:input).permit(:annual_taxable_income_clp, :annual_tax_withheld_clp)
  end

  def create_output
    calculator = TaxCalculator.new(@input.annual_taxable_income_clp, @input.annual_tax_withheld_clp)
    @input.outputs.create!(
      tax_year: @input.tax_year,
      rules_version: TaxCalculator::RULES_VERSION,
      calculated_tax_clp: calculator.calculated_tax_clp,
      withheld_tax_clp: @input.annual_tax_withheld_clp,
      inputs_snapshot: { income: @input.annual_taxable_income_clp, withheld: @input.annual_tax_withheld_clp },
      breakdown: { factor: calculator.bracket[:factor], deduction: calculator.bracket[:deduction] }
    )
  end
end
