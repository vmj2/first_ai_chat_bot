# One turn at a time. Only sanitized amounts reach the draft. The file, the
# arithmetic and previous report data are never passed to the language model.
class ChatInterview
  MONTHS = %w[enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre].freeze
  TYPES = {
    "salary" => "Liquidación", "rate" => "Cambio de sueldo", "bonus" => "Bono adicional",
    "interest" => "Interés bancario", "dividend" => "Dividendo afecto",
    "gain" => "Mayor valor afecto", "other" => "Otra inversión afecta", "excluded" => "Fuera del IGC"
  }.freeze
  ACTIONS = ["Agregar bono", "Agregar liquidación", "Cambio de sueldo", "Agregar inversión", "Corregir datos"].freeze
  NO_MORE = {
    "employers" => "Se consideran solo los empleadores registrados.",
    "bonuses" => "No se agregan bonos fuera de los informados.",
    "investments" => "Se consideran solo las rentas de inversión registradas."
  }.freeze
  REFERENCE = /\b(?:reporte|informe|calculo)\s*(?:n(?:ro|umero)?\.?\s*)?#?\s*(\d{1,15})\b/
  LIMIT = 2_000_000_000
  CANCELED = "Cancelé el borrador. Los reportes anteriores siguen intactos.".freeze

  attr_reader :message

  def initialize(chat, message, slip: nil, source: nil)
    @chat = chat
    @owner = chat.user
    @message = message.strip
    @text = I18n.transliterate(@message).downcase.strip.delete_prefix("¿").delete_suffix("?")
    @slip = slip
    @source = source
    @state = chat.report_draft.fetch("interview", {}).deep_dup
    @step = @state["step"]
  end

  def applicable?
    glossary_answer || @slip || @source || @step || reference_id || @text.match?(/ultimo (reporte|informe)/) ||
      (calculate? && !@text.match?(/\A(?:como|por que|cuando|que)\b/)) ||
      @text.match?(/\A(usar un reporte|calcular|calcula|proyectar|estimar|iniciar proyeccion|corregir datos|editar supuestos|otro empleador|cambiar periodo|ingresar a mano|cancelar|ver supuestos)\b/) ||
      @text.match?(/\b(agrega|anade|incluye|suma|tengo|recibi|tuve|quiero agregar|declara|subir|adjuntar|ingresar)\w*\b/) && kind ||
      @text.match?(/\A(total anual|liquidacion|bono|inversion|dividendo|interes bancario|cambio de sueldo|aumento de sueldo|sueldo mensual)\b/) ||
      (@chat.input_id && kind)
  end

  def reply
    if (explanation = glossary_answer)
      return @step ? "#{explanation}\n\nSigamos: #{@state['question']}" : explanation
    end

    return cancel if @text == "cancelar" && !@slip
    return "Elige «Usar reporte» en el encabezado del chat para ver tus reportes." if @text == "usar un reporte"
    if @step && (reference_id || @text.match?(/ultimo (reporte|informe)/)) && (@state["row"] || @state["changed"])
      return retry_question("Antes de usar otro reporte, termina el cálculo o cancela el borrador.")
    end

    select_scenario
    return @unavailable if @unavailable
    if @slip
      @message = "Adjunté una liquidación en PDF."
      return read_salary
    end
    if @step && !@explicit_source
      return answer
    end

    if @chat.report_draft.keys.intersect?(%w[annual_taxable_income_clp annual_tax_withheld_clp]) && calculate? && !@source && @rows.empty?
      return confirm_annual
    end
    return corrections if @text.match?(/corregir|editar supuestos|cambiar periodo/)
    return start_kind(kind) if kind
    if @source
      if @text.include?("ver supuestos")
        notes = @source.outputs.last&.inputs_snapshot&.dig("assumptions")
        return "Supuestos del reporte ##{@source.id}\n\n" + notes.map { |note| "- #{note}" }.join("\n") if notes.present?
      end
      return "El reporte ##{@source.id} ya está guardado. Puedes agregar datos para crear otra versión." if calculate? && !@explicit_source
      return ask("choose", "Usaré una copia del reporte ##{@source.id} (año tributario #{@source.tax_year}). El original se conserva. ¿Qué quieres agregar o corregir?", ACTIONS)
    end
    return finish if calculate? && @rows.any?
    return review if @rows.any?
    ask("choose", "¿Con qué dato empezamos? También puedes adjuntar una liquidación con el clip.", ["Ingresar liquidación", "Total anual 2025", "Agregar inversión"])
  end

  private

  def glossary_answer
    TaxGlossary.answer(I18n.transliterate(@message.delete_prefix("¿").delete_suffix("?")).downcase.strip) unless @slip
  end

  def select_scenario
    id = reference_id
    @explicit_source = @source || id || @text.match?(/ultimo (reporte|informe)/)
    if @explicit_source
      @source = @owner.inputs.find_by(id: id) if id
      @source ||= @owner.inputs.order(id: :desc).first unless id
      @state = {}
      @step = nil
    elsif @step
      @source = @owner.inputs.find_by(id: @state["source_id"]) if @state["source_id"]
    elsif @chat.input_id
      @source = @owner.inputs.find_by(id: @chat.input_id)
    end
    if (@explicit_source || @state["source_id"]) && !@source
      @unavailable = "Ese reporte no está disponible en tu cuenta. Elige otro o inicia una consulta."
      return
    end
    @state["source_id"] = @source.id if @source
    @data = @state["data"] ||= initial_data
    @rows = @data["rows"]
    @row = @state["row"]
    @confirmed = @state["confirmed"] ||= {}
  end

  def initial_data
    original = @source&.outputs&.last&.inputs_snapshot&.dig("scenario")
    return original.deep_dup if original
    prior = @chat.report_draft["projection"] unless @source
    return prior.deep_dup if prior && prior["rows"].any?

    data = { "rows" => [], "periods" => {}, "project" => true, "version" => 0, "onlyInterest" => false }
    if @source
      data["year"] = @source.tax_year - 1
      data["annual"] = { "income" => @source.annual_taxable_income_clp, "withheld" => @source.annual_tax_withheld_clp }
    end
    data
  end

  def reference_id
    @text[REFERENCE, 1]&.to_i unless @text.match?(/\b(?:reporte|informe) (?:2025|2026|2027)\b/)
  end

  def ask(step, question, choices = [])
    @state.merge!("step" => step, "question" => question, "choices" => choices)
    @chat.update!(report_draft: @chat.report_draft.slice("projection").merge("interview" => @state))
    question
  end

  def retry_question(reason = "No pude identificar la respuesta.")
    "#{reason} #{@state['question']}"
  end

  def cancel
    @chat.update!(report_draft: @chat.report_draft.except("interview"))
    CANCELED
  end

  def yes?
    @text.match?(/\A(si|dale|ok|correcto|confirmo|todo el ano|de enero a diciembre|afirmativo)\b/)
  end

  def no?
    @text.match?(/\A(no|ningun[oa]?|nada|sin (bonos|inversiones|otros))\b/)
  end

  def calculate?
    @text.match?(/\b(calcul(ar|a|ame|alo|emos)|genera(?:r)? (?:el |un |mi )?(?:reporte|informe)|(?:haz|hacer|quiero) (?:el |un |mi )?calculo|estim(ar|a) (?:la|mi) renta)\b/)
  end

  def kind
    case @text
    when /total anual|certificado n/ then "annual"
    when /cambio de sueldo|aumento (?:de sueldo|salarial)|aument[oae] mi sueldo|subieron el sueldo/ then "rate"
    when /liquidacion|sueldo mensual|ingresar a mano|otro empleador/ then "salary"
    when /bono|aguinaldo/ then "bonus"
    when /interes(?:es)?\b/ then "interest"
    when /dividendo/ then "dividend"
    when /mayor valor|ganancia/ then "gain"
    when /fuera del igc/ then "excluded"
    when /otra inversion/ then "other"
    when /inversion/ then "investment"
    end
  end

  def amount(strict: true)
    text = strict ? @text : @text.gsub(REFERENCE, "").gsub(/\b20(?:25|26)\b/, "")
    return 0 if strict && @text.match?(/\A(cero|sin retencion|nada|ninguno)\z/)
    numbers = text.scan(/(?<![-\d.,])(?:\d{1,3}(?:\.\d{3})+|\d+)(?![\d.,]|\s*%)/)
    return unless numbers.one? && !text.match?(/[-−]|millones|mil\b|por ciento/)
    value = numbers.first.delete(".").to_i
    value if value <= LIMIT && (strict || value >= 100)
  end

  def month
    return @text.to_i if @text.match?(/\A(?:0?[1-9]|1[0-2])\z/)
    matches = MONTHS.each_index.select { |i| @text.match?(/\b#{MONTHS[i]}\b/) }
    matches.first + 1 if matches.one?
  end

  def peso(value)
    "$#{ActiveSupport::NumberHelper.number_to_delimited(value, delimiter: '.')}"
  end

  def answer
    case @step
    when "slip_conflict"
      return retry_question unless yes? || no?
      pending = @state.delete("pending_slip")
      @state.merge!(pending.fetch("previous"))
      @step = @state["step"]
      return ask(@step, @state["question"], @state["choices"]) if no?
      return salary(pending.fetch("slip"), replace: pending.fetch("replace"))
    when "choose"
      return corrections if @text.match?(/corregir|cambiar periodo/)
      return salary({}) if yes? && @state["manual"]
      return start_kind(kind) if kind
      return finish if calculate? && (@rows.any? || @data["annual"])
      retry_question
    when "year"
      return retry_question unless %w[2025 2026].include?(@text)
      @data["year"] = @text.to_i
      next_field
    when "payer" then choose_payer
    when "month"
      return retry_question unless month
      @row["month"] = month
      next_field
    when "base", "tax", "included" then enter_amount
    when "period" then period
    when "start", "end" then interval
    when "replace"
      return accept_row if yes?
      return cancel_row if no?
      retry_question
    when "accept"
      return accept_row if yes? || (calculate? && !@state["duplicate"])
      return edit_row if no? || @text.include?("corregir")
      retry_question
    when "employers", "bonuses", "investments" then clarify
    when "exemption"
      return retry_question unless yes? || no?
      @data["onlyInterest"] = yes?
      @confirmed["exemption"] = yes? ? "Se confirmó el supuesto de solo sueldos e intereses bancarios." : "No se aplicó la exención de intereses."
      finish
    when "correct" then select_correction
    when "edit" then change_row
    when "annual_income", "annual_tax", "annual_confirm" then annual
    when "investment"
      return start_kind(kind) if TYPES.key?(kind) && !PayrollProjection::JOBS.include?(kind)
      retry_question
    end
  end

  def start_kind(type)
    if type == "investment"
      return ask("investment", "¿Qué tipo de inversión quieres incorporar?", TYPES.values.last(5))
    end
    return confirm_annual if type == "annual"
    if type == "salary"
      if @text.match?(/agregar liquidacion|adjuntar|subir/)
        @state["manual"] = true
        return ask("choose", "Puedes adjuntar la liquidación con el clip. ¿Prefieres ingresarla a mano?", ["Ingresar a mano"])
      end
      return salary({})
    end

    job = PayrollProjection::JOBS.include?(type)
    return annual_conflict if @data["annual"] && type == "rate"
    year = @text[/\b20\d{2}\b/]&.to_i
    if year && (![2025, 2026].include?(year) || (@data["year"] && @data["year"] != year))
      return "Usa una consulta por año de ingresos (2025 o 2026). Este dato no se agregó."
    end
    @data["year"] ||= year
    @row = @state["row"] = {
      "kind" => type, "payer" => job ? nil : 0, "month" => job ? month : 0,
      "base" => amount(strict: false), "included" => 0
    }
    @row["tax"] = nil if type == "rate"
    @row["tax"] = 0 if type == "excluded"
    next_field
  end

  # A PDF can arrive after any number of manual answers or a partial reading.
  # Only the structured fields are available here. Never overwrite a conflicting
  # answer or combine two different months without asking the user.
  def read_salary
    return retry_question("Primero confirma cuál liquidación usar.") if @step == "slip_conflict"
    if @row && @row["kind"] != "salary"
      return retry_question("Termina este registro y vuelve a adjuntar la liquidación.")
    end
    return annual_conflict if @data["annual"]
    year = @slip["year"]
    other_year = year && @data["year"] && year != @data["year"]
    if (year && ![2025, 2026].include?(year)) || (other_year && (@source || @rows.any?))
      reason = "El PDF corresponde a #{year}. Usa una consulta por año de ingresos (2025 o 2026)."
      return @step ? retry_question(reason) : reason
    end

    other_month = @row && @row["month"] && @slip["month"] && @row["month"] != @slip["month"]
    conflict = if other_year
      "Elegiste #{@data['year']} y el PDF corresponde a #{year}."
    elsif other_month
      "Estábamos completando #{MONTHS[@row['month'] - 1]} y el PDF es de #{MONTHS[@slip['month'] - 1]}."
    elsif @row
      labels = { "base" => "base tributable", "tax" => "retención", "included" => "bono incluido" }
      differences = labels.filter_map do |key, label|
        next if @row[key].nil? || @slip[key].nil? || @row[key] == @slip[key]
        "#{label} de #{peso(@slip[key])} en vez de #{peso(@row[key])}"
      end
      "El PDF indica #{differences.join(', ')}." if differences.any?
    end
    return salary(@slip) unless conflict

    @state["pending_slip"] = {
      "slip" => @slip, "replace" => !!(other_year || other_month),
      "previous" => @state.slice("step", "question", "choices")
    }
    ask("slip_conflict", "#{conflict} ¿Uso el PDF en lugar de los datos pendientes?",
      ["Sí, usar el PDF", "No, conservar mis datos"])
  end

  def salary(slip, replace: false)
    return annual_conflict if @data["annual"]
    @state.delete("manual")
    @data["year"] = slip["year"] if slip["year"]
    payer = @row&.dig("payer") || @state.delete("new_payer")
    @state.delete("index") if @step == "replace"
    @row = { "kind" => "salary", "payer" => payer } if replace || !@row
    fields = slip.slice("month", "base", "tax", "included").compact
    @row.merge!(fields)
    @row["included"] ||= 0 if slip["possibleBonus"] == false && fields["base"]
    @row["included"] = nil if @row["base"] && @row["included"].to_i > @row["base"]
    @state["row"] = @row
    question = next_field
    return question if slip.empty? || !%w[year payer month base tax included].include?(@state["step"])

    read = []
    read << MONTHS[fields["month"] - 1] if fields["month"]
    read << slip["year"] if slip["year"]
    read << "base tributable #{peso(fields['base'])}" if fields["base"]
    read << "retención #{peso(fields['tax'])}" if fields["tax"]
    read << "bono incluido #{peso(fields['included'])}" if fields["included"].to_i.positive?
    summary = read.empty? ? "No pude identificar los datos en el PDF." : "Leí en el PDF #{read.join(', ')}."
    "#{summary} #{question}"
  end

  def annual_conflict
    "El reporte ya agrupa los sueldos del año. Para evitar duplicarlos, corrige el total anual o abre una consulta nueva para tus liquidaciones."
  end

  def payers
    @rows.map { |r| r["payer"] }.select(&:positive?).uniq.sort
  end

  def next_field
    type = @row["kind"]
    return ask("year", "¿De qué año son los ingresos?", %w[2026 2025]) unless @data["year"]
    if !@row["payer"]
      if payers.empty? || (@data["annual"] && type == "bonus")
        @row["payer"] = 1
      elsif type != "salary" && payers.one?
        @row["payer"] = payers.first
      else
        choices = payers.map { |p| "Empleador #{p}" }
        choices << "Otro empleador" if payers.size < 8 && type == "salary"
        return ask("payer", "¿A qué empleador corresponde #{TYPES[type].downcase}?", choices)
      end
    end
    unless @row["month"]
      label = { "salary" => "la liquidación", "rate" => "el cambio de sueldo", "bonus" => "el bono" }
      return ask("month", "¿A qué mes de #{@data['year']} corresponde #{label.fetch(type)}?")
    end
    unless @row["base"]
      question = case type
      when "salary" then "¿Qué base tributable figura en la liquidación, después de cotizaciones y antes del impuesto?"
      when "rate" then "¿Cuál es la nueva base tributable mensual completa, sin bonos puntuales?"
      when "bonus" then "¿Cuál es la parte tributable de ese bono adicional, sin incluir montos ya registrados?"
      when "interest" then "¿Cuánto suman los intereses reales positivos actualizados del certificado bancario?"
      when "excluded" then "¿Qué monto quieres dejar fuera del cálculo?"
      else "¿Qué monto anual actualizado figura como afecto al IGC en tu certificado? Usa la base afecta, no el total de la venta."
      end
      return ask("base", question)
    end
    unless @row.key?("tax")
      if type == "salary"
        return ask("tax", "¿Cuál es el impuesto único retenido del mes en pesos? Si no hubo retención, indica 0.")
      elsif type == "bonus"
        choices = @data["annual"] ? [] : ["Estimar retención"]
        return ask("tax", "¿Cuánto te retuvieron por ese bono adicional? Indica 0 si no hubo retención.", choices)
      else
        return ask("tax", "¿Qué crédito reembolsable aplicable indica el certificado? Indica 0 si no corresponde.", ["0"])
      end
    end
    if @row["included"].nil?
      return ask("included", "¿Cuánto de la base corresponde a un bono tributable puntual ya incluido? Ese monto no se repetirá. Si no hay, responde 0.", ["0"])
    end
    review_row
  end

  def choose_payer
    if @text.include?("otro") && @row["kind"] == "salary"
      @row["payer"] = ((1..8).to_a - payers).first
    else
      id = @text[/\d+/]&.to_i
      id = payers.first if payers.one? && (yes? || @text.include?("mismo"))
      return retry_question unless payers.include?(id)
      @row["payer"] = id
    end
    next_field
  end

  def enter_amount
    if @step == "tax" && @row["kind"] == "bonus" && !@data["annual"] && @text.match?(/estima|no se/)
      @row["tax"] = nil
    else
      value = amount
      return retry_question("Indica un solo monto en pesos enteros.") unless value
      return retry_question("El monto debe ser positivo.") if @step == "base" && value.zero? && @row["kind"] != "salary"
      return retry_question("No puede superar la base.") if @step == "included" && value > @row["base"]
      @row[@step] = value
      if @step == "base" && @row["kind"] == "salary" && @row["included"].to_i > value
        @row["included"] = nil
      end
    end
    next_field
  end

  def description(row)
    month = row["month"].positive? ? " de #{MONTHS[row['month'] - 1]} · empleador #{row['payer']}" : ""
    text = "#{TYPES.fetch(row['kind'])}#{month} · #{@data['year']}. Base #{peso(row['base'])}"
    text += ", bono incluido #{peso(row['included'])}" if row["included"].positive?
    label = row["payer"].positive? ? "retención" : "crédito"
    text += ", #{label} #{row['tax'] ? peso(row['tax']) : 'estimada'}" unless row["kind"] == "excluded"
    text
  end

  def review_row
    type = @row["kind"]
    @state.delete("duplicate")
    if %w[salary rate].include?(type)
      slot = @rows.index { |r| %w[salary rate].include?(r["kind"]) && r.values_at("payer", "month") == @row.values_at("payer", "month") }
      if slot && slot != @state["index"]
        if @state["index"]
          @row["month"] = nil
          return ask("month", "Ese mes ya tiene una base de este empleador. ¿A qué otro mes corresponde el registro?")
        end
        @state["index"] = slot
        return ask("replace", "#{description(@row)}. Ya existe una base para este mes. ¿Reemplazo la anterior sin sumarla dos veces?", ["Sí, reemplazar", "No"])
      end
      first_salary = @rows.none? { |r| r["payer"] == @row["payer"] && %w[salary rate].include?(r["kind"]) }
      if type == "salary" && (first_salary || @state.delete("change_period"))
        base = @row["base"] - @row["included"]
        return ask("period", "#{description(@row)}. ¿Aplico la base regular de #{peso(base)} de enero a diciembre para los meses sin liquidación?", ["Sí, todo el año", "Solo ese mes", "Otro período", "Corregir datos"])
      end
    end
    if @row["payer"].positive? && (range = @data["periods"][@row["payer"].to_s]) && !@row["month"].between?(range["start"], range["end"])
      return ask("start", "#{description(@row)}. El mes está fuera del intervalo actual. ¿Desde qué mes debo considerar a este empleador?")
    end
    if @rows.each_with_index.any? { |r, i| i != @state["index"] && r == @row }
      @state["duplicate"] = true
      return ask("accept", "#{description(@row)}. Hay un registro idéntico. ¿Es un pago diferente que debo sumar?", ["Sí", "No, corregir"])
    end
    ask("accept", "#{description(@row)}. ¿Está bien este registro?", ["Sí", "Corregir datos"])
  end

  def period
    return edit_row if @text.match?(/corregir|editar/)
    endpoints = @text.scan(/\b(?:#{MONTHS.join('|')})\b/).map { |m| MONTHS.index(m) + 1 }
    return set_interval(*endpoints) if endpoints.size == 2
    if endpoints.one? && @text.match?(/\bhasta\b/)
      @state["end"] = endpoints.first
      return ask("start", "Tomaré #{MONTHS[endpoints.first - 1]} como último mes. ¿Desde qué mes se aplica este sueldo?")
    end
    if endpoints.one? && @text.match?(/\b(desde|a partir)\b/)
      @state["start"] = endpoints.first
      return ask("end", "Tomaré #{MONTHS[endpoints.first - 1]} como primer mes. ¿Hasta qué mes se aplica este sueldo?")
    end
    if endpoints.one? && @text.match?(/\b(solo|unicamente) (?:el mes de )?#{MONTHS[endpoints.first - 1]}\b/)
      return set_interval(endpoints.first, endpoints.first)
    end
    return set_interval(@row["month"], @row["month"]) if @text.match?(/solo (?:ese|este|un|el) mes|unicamente ese mes/)
    return set_interval(1, 12) if yes? && endpoints.empty? && !@text.match?(/\b(pero|excepto|menos|hasta|desde)\b/)
    return ask("start", "¿Desde qué mes se aplica este sueldo?") if no? || @text.include?("otro periodo")
    retry_question
  end

  def interval
    return retry_question("Indica un mes, por ejemplo marzo.") unless month
    if @step == "start"
      return set_interval(month, @state.delete("end")) if @state["end"]
      @state["start"] = month
      return ask("end", "¿Hasta qué mes se aplica?")
    end
    set_interval(@state["start"], month)
  end

  def set_interval(first, last)
    dates = @rows.each_with_index.filter_map { |r, i| r["month"] if r["payer"] == @row["payer"] && i != @state["index"] }
    dates << @row["month"]
    unless dates.all? { |n| n.between?(first, last) }
      return ask("start", "El intervalo debe incluir los meses registrados de este empleador. ¿Desde qué mes se aplica?")
    end
    @data["periods"][@row["payer"].to_s] = { "start" => first, "end" => last }
    @data["project"] = true
    accept_row
  end

  def accept_row
    @data["periods"][@row["payer"].to_s] ||= { "start" => 1, "end" => 12 } if @row["payer"].positive?
    @rows[@state["index"] || @rows.size] = @row
    @state["changed"] = true
    @confirmed.delete("exemption")
    @data["onlyInterest"] = false
    clear_row
    return finish if calculate?
    review
  end

  def clear_row
    @state.except!("row", "index", "change_period", "start", "end", "duplicate")
    @row = nil
  end

  def cancel_row
    clear_row
    review
  end

  def review
    if @rows.empty? && !@data["annual"]
      return ask("choose", "¿Qué ingreso quieres registrar?", ["Ingresar liquidación", "Agregar inversión"])
    end
    if !@data["annual"] && !@confirmed["employers"]
      question = payers.empty? ? "¿También recibiste un sueldo?" : "¿Hay otro empleador que debamos considerar?"
      return ask("employers", question, ["No", payers.empty? ? "Sí" : "Sí, otro empleador", "Calcular con lo ingresado"])
    end
    unless @confirmed["bonuses"]
      return ask("bonuses", "¿Hay algún bono adicional que aún no esté incluido en los montos?", ["No", "Agregar bono", "Calcular con lo ingresado"])
    end
    unless @confirmed["investments"]
      return ask("investments", "¿Falta incluir alguna renta de inversiones?", ["No", "Agregar inversión", "Calcular con lo ingresado"])
    end
    finish
  end

  def clarify
    return finish if calculate?
    return corrections if @text.match?(/corregir|editar|cambiar periodo/)
    if no?
      @confirmed[@step] = NO_MORE.fetch(@step)
      return review
    end
    if @text.include?("otro empleador") || (@step == "employers" && yes? && !kind)
      next_id = ((1..8).to_a - payers).first
      return retry_question("Ya hay ocho empleadores.") unless next_id
      @state["new_payer"] = next_id
      @state["manual"] = true
      return ask("choose", "Adjunta la liquidación del empleador #{next_id} con el clip. ¿Prefieres ingresarla a mano?", ["Ingresar a mano"])
    end
    return start_kind(kind) if kind
    return start_kind("bonus") if @step == "bonuses" && yes?
    return start_kind("investment") if @step == "investments" && yes?
    retry_question
  end

  def corrections
    return confirm_annual if @data["annual"] && @rows.empty?
    return salary({}) if @rows.empty?
    list = @rows.map.with_index { |r, i| "#{i + 1}. #{description(r)}" }.join("\n\n")
    choices = @rows.size <= 8 ? (1..@rows.size).map(&:to_s) : []
    choices << "Total anual" if @data["annual"]
    ask("correct", "#{list}\n\n¿Qué registro quieres cambiar? Escribe su número.", choices)
  end

  def select_correction
    return confirm_annual if @data["annual"] && @text == "total anual"
    return retry_question unless @text.match?(/\A\d{1,3}\z/) && @text.to_i.between?(1, @rows.size)
    @state["index"] = @text.to_i - 1
    @row = @state["row"] = @rows[@state["index"]].dup
    edit_row
  end

  def edit_row
    choices = ["Base"]
    choices << "Retención o crédito" unless %w[rate excluded].include?(@row["kind"])
    choices << "Mes" if @row["payer"].positive?
    choices += ["Bono incluido", "Período"] if @row["kind"] == "salary"
    choices << "Quitar registro" if @state["index"]
    ask("edit", "¿Qué quieres cambiar de este registro?", choices)
  end

  def change_row
    case @text
    when /base|monto/ then @row["base"] = nil
    when /retencion|credito/ then @row.delete("tax") unless %w[rate excluded].include?(@row["kind"])
    when /bono/ then @row["included"] = nil if @row["kind"] == "salary"
    when /mes/ then @row["month"] = nil if @row["payer"].positive?
    when /periodo/
      @state["change_period"] = true
    when /quitar|eliminar/
      return retry_question unless @state["index"]
      @rows.delete_at(@state["index"])
      @data["periods"].delete(@row["payer"].to_s) unless payers.include?(@row["payer"])
      @data["onlyInterest"] = false
      @confirmed.delete("exemption")
      @state["changed"] = true
      return cancel_row
    else return retry_question
    end
    next_field
  end

  def confirm_annual
    return annual_conflict if @rows.any? { |r| %w[salary rate].include?(r["kind"]) } || @data["year"] == 2026
    @data["year"] = 2025
    unless @data["annual"]
      draft = @chat.report_draft
      @data["annual"] = { "income" => draft["annual_taxable_income_clp"], "withheld" => draft["annual_tax_withheld_clp"] }
    end
    values = @data["annual"]
    if values["income"].nil? || @source || @step == "correct"
      ask("annual_income", "¿Cuál fue tu renta tributable anual actualizada de 2025, sumando todos los empleadores?")
    else
      annual_question
    end
  end

  def annual_question
    totals = @data["annual"]
    return ask("annual_tax", "¿Cuánto impuesto te retuvieron en total en 2025, ya actualizado?") if totals["withheld"].nil?

    ask("annual_confirm", "Para 2025 tengo #{peso(totals['income'])} de sueldo tributable actualizado y #{peso(totals['withheld'])} de retención. ¿Son correctos?", ["Sí", "No"])
  end

  def annual
    if @step == "annual_confirm"
      if yes?
        @state["changed"] = true
        return finish if calculate?
        return review
      end
      return ask("annual_income", "¿Cuál es la base anual actualizada correcta?") if no?
      return retry_question
    end
    return retry_question("Ingresa pesos enteros.") unless amount
    if @step == "annual_income"
      @data["annual"] = { "income" => amount }
    else
      @data["annual"]["withheld"] = amount
    end
    annual_question
  end

  def finish
    if !@confirmed["exemption"] && @rows.any? { |r| r["kind"] == "interest" } &&
        @rows.all? { |r| %w[salary bonus rate interest].include?(r["kind"]) } &&
        (@data["annual"] || @rows.any? { |r| r["kind"] == "salary" && r["base"].positive? })
      return ask("exemption", "¿Solo tuviste sueldos como dependiente e intereses de depósitos bancarios o cuentas de ahorro que cumplen los requisitos para evaluar la exención de 20 UTM?", ["Sí", "No"])
    end
    if @source && !@state["changed"]
      return ask("choose", "El reporte ##{@source.id} sigue igual. ¿Qué dato quieres modificar?", ACTIONS)
    end
    notes = @confirmed.values
    notes << "Se usaron solo los datos registrados, sin asumir otros ingresos." unless NO_MORE.keys.all? { |k| @confirmed[k] }
    input = ProjectionReport.call(user: @owner, data: @data, source: @source, confirmations: notes)
    @chat.update!(input: input, report_draft: {})
    output = input.outputs.last
    totals = output.inputs_snapshot.fetch("totals")
    label = output.balance_clp.positive? ? "Posible pago" : "Posible devolución"
    result = output.balance_clp.zero? ? "Sin diferencia" : "#{label} de #{peso(output.balance_clp.abs)}"
    status = input.tax_year == 2027 ? " · provisional" : ""
    "Guardé el reporte ##{input.id} (año tributario #{input.tax_year}#{status}). #{result}.\n\n" \
      "Base anual actualizada: #{peso(totals['adjusted'])}. Impuesto estimado: #{peso(output.calculated_tax_clp)}. " \
      "Retenciones actualizadas y créditos: #{peso(output.withheld_tax_clp)}." \
      "#{totals['overlap'] ? ' Hay empleadores coincidentes. Revisa la reliquidación si fueron simultáneos.' : ''}"
  end
end
