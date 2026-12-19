module ApplicationHelper
  # Older messages and immutable snapshots used both spaced and compact labels.
  def expand_tax_year(text)
    text.to_s.gsub(/\bA\.?T\.?\s*(?=\d{4}\b)/, "año tributario ").gsub(/\bAT\b/, "año tributario")
  end
end
