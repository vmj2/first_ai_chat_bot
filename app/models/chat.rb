class Chat < ApplicationRecord
  belongs_to :user_info
  has_many :messages, dependent: :destroy
  has_many :tax_reports, dependent: :destroy
end
