namespace :db do
  desc "Give each database role only what db/permissions.sql lists"
  task permissions: :environment do
    ActiveRecord::Base.connection.execute(Rails.root.join("db/permissions.sql").read)
  end

  desc "Let the roles log in, with the passwords in ROLE_PASSWORDS, a JSON object"
  task role_passwords: :environment do
    connection = ActiveRecord::Base.connection
    # The statements contain the passwords, so they must not reach the log.
    ActiveRecord::Base.logger.silence(Logger::ERROR) do
      JSON.parse(ENV.fetch("ROLE_PASSWORDS")).each do |role, password|
        connection.execute("ALTER ROLE #{connection.quote_table_name(role)} LOGIN PASSWORD #{connection.quote(password)}")
      end
    end
  end
end

%w[db:migrate db:prepare].each do |name|
  Rake::Task[name].enhance { Rake::Task["db:permissions"].execute }
end
