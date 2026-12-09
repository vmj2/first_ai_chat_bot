class Input < ApplicationRecord
  belongs_to :user
  has_many :chats, dependent: :destroy
  has_many :outputs
end
