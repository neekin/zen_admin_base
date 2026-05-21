Rails.application.config.to_prepare do
  Admin::ResourceRegistry.load_default!
end
