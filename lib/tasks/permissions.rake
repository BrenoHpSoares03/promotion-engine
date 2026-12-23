namespace :db do
  desc "Give each database role only what db/permissions.sql lists"
  task permissions: :environment do
    ActiveRecord::Base.connection.execute(Rails.root.join("db/permissions.sql").read)
  end
end

%w[db:migrate db:prepare].each do |name|
  Rake::Task[name].enhance { Rake::Task["db:permissions"].execute }
end
