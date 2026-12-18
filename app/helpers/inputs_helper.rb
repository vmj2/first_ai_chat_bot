module InputsHelper
  def clp(amount)
    "$#{number_with_delimiter(amount.round, delimiter: '.')}"
  end

  def percent(factor)
    "#{number_with_precision(factor * 100, precision: 1, strip_insignificant_zeros: true, separator: ',')}%"
  end

  def result_label(output)
    if output.balance_clp.positive?
      "Pagarías"
    elsif output.balance_clp.negative?
      "Te devolverían"
    else
      "Ni pagas ni te devuelven"
    end
  end

  def result_class(output)
    if output.balance_clp.positive?
      "amount-pay"
    elsif output.balance_clp.negative?
      "amount-refund"
    else
      "amount-none"
    end
  end

  def breakdown_sentence(input, output)
    factor = output.breakdown["factor"].to_f
    deduction = output.breakdown["deduction"].to_f

    if factor.zero?
      limit = output.breakdown["exempt_limit_clp"] || TaxCalculator::BRACKETS.first[:up_to]
      "Tu ingreso está en el tramo exento: hasta #{clp(limit)} al año no se paga impuesto."
    else
      "Tu ingreso está en el tramo de #{percent(factor)}: " \
        "#{clp(input.annual_taxable_income_clp)} × #{percent(factor)} − #{clp(deduction)} de rebaja = #{clp(output.calculated_tax_clp)}."
    end
  end
end
