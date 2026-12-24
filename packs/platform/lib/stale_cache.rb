# A cache that prefers an old value to no answer.
#
# When a value gets old, one caller loads it again and the others keep using the old one, so a popular key never sends
# everyone to the database at once. When the database is down, the old value still answers, marked as an estimate.
# Without Redis, every call loads from the database.
class StaleCache
  Entry = Data.define(:value, :estimate)

  KEPT_FOR = 1.hour
  REFRESH_TIME = 5.seconds

  def initialize(name, fresh_for:)
    @name = name
    @fresh_for = fresh_for
  end

  # A nil is not stored, and the old value is forgotten.
  def fetch(id, &load)
    value, loaded_at = Rails.cache.read(key(id))
    return Entry.new(value: load_and_store(id, &load), estimate: false) unless loaded_at

    age = Time.current.to_f - loaded_at
    if age > @fresh_for && first_to_refresh?(id)
      begin
        return Entry.new(value: load_and_store(id, &load), estimate: false)
      rescue *DatabaseOutage::ERRORS
        return Entry.new(value:, estimate: true)
      end
    end
    # A refresh takes less than this, so an older value means that the refreshes are failing.
    Entry.new(value:, estimate: age > @fresh_for + REFRESH_TIME)
  end

  def delete(id) = Rails.cache.delete(key(id))

  private

  def key(id) = "#{@name}:#{id}"

  def first_to_refresh?(id)
    Rails.cache.write("#{key(id)}:refreshing", 1, unless_exist: true, expires_in: REFRESH_TIME)
  end

  def load_and_store(id)
    loaded_at = Time.current.to_f
    yield.tap do |value|
      value.nil? ? delete(id) : Rails.cache.write(key(id), [ value, loaded_at ], expires_in: KEPT_FOR)
      Rails.cache.delete("#{key(id)}:refreshing")
    end
  end
end
