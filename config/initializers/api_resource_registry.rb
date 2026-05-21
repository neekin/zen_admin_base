Rails.application.config.to_prepare do
  Api::ResourceRegistry.load_default!
end
