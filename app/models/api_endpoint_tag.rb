class ApiEndpointTag < ApplicationRecord
  belongs_to :api_endpoint, inverse_of: :api_endpoint_tags
  belongs_to :tag

  validates :tag_id, uniqueness: { scope: :api_endpoint_id }
end
