namespace :stores do
  desc "Create a store and show its API key, which is not stored and cannot be shown again"
  task :create, [ :name ] => :environment do |_, args|
    _, api_key = Campaigns::Store.create_with_key!(args.fetch(:name))
    puts api_key
  end
end
