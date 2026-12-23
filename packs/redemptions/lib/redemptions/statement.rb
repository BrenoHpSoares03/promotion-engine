module Redemptions
  # SQL that ActiveRecord cannot write.
  module Statement
    # Returns the values of the only column.
    def self.execute(sql, **binds)
      Campaigns::Limit.connection.exec_query(Campaigns::Limit.sanitize_sql([ sql, binds ])).rows.flatten
    end

    def self.array(values) = PG::TextEncoder::Array.new.encode(values)
  end
end
