# The errors that mean "PostgreSQL cannot answer now", unlike the ones that a wrong query causes.
module DatabaseOutage
  ERRORS = [
    ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed, ActiveRecord::QueryCanceled,
    ActiveRecord::LockWaitTimeout, ActiveRecord::Deadlocked
  ].freeze
end
