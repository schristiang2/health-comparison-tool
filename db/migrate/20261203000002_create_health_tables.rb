class CreateHealthTables < ActiveRecord::Migration[8.0]
  def change
    create_table :connections do |t|
      t.string :provider, null: false
      t.string :external_user_id
      t.text :access_token
      t.text :refresh_token
      t.datetime :expires_at
      t.string :scopes
      t.string :status, null: false, default: "connected"
      t.datetime :last_synced_at
      t.text :last_error
      t.timestamps

      t.index :provider, unique: true
    end

    create_table :metric_samples do |t|
      t.string :source, null: false
      t.string :metric, null: false
      t.decimal :value, precision: 12, scale: 4, null: false
      t.string :unit
      t.datetime :start_at, null: false
      t.datetime :end_at, null: false
      t.string :device
      t.string :fingerprint, null: false
      t.jsonb :metadata, null: false, default: {}
      t.timestamps

      t.index :fingerprint, unique: true
      t.index [ :metric, :start_at ]
      t.index [ :source, :metric, :start_at ]
    end

    create_table :sleep_sessions do |t|
      t.string :source, null: false
      t.datetime :start_at, null: false
      t.datetime :end_at, null: false
      t.integer :asleep_minutes
      t.integer :deep_minutes
      t.integer :rem_minutes
      t.integer :light_minutes
      t.integer :awake_minutes
      t.integer :in_bed_minutes
      t.decimal :efficiency, precision: 5, scale: 2
      t.decimal :score, precision: 5, scale: 2
      t.boolean :nap, null: false, default: false
      t.string :device
      t.string :fingerprint, null: false
      t.jsonb :metadata, null: false, default: {}
      t.timestamps

      t.index :fingerprint, unique: true
      t.index [ :source, :start_at ]
    end

    create_table :workouts do |t|
      t.string :source, null: false
      t.string :activity_type, null: false
      t.datetime :start_at, null: false
      t.datetime :end_at, null: false
      t.decimal :energy_kcal, precision: 10, scale: 2
      t.decimal :distance_meters, precision: 12, scale: 2
      t.decimal :average_heart_rate, precision: 6, scale: 2
      t.decimal :max_heart_rate, precision: 6, scale: 2
      t.decimal :strain, precision: 6, scale: 3
      t.string :device
      t.string :fingerprint, null: false
      t.jsonb :metadata, null: false, default: {}
      t.timestamps

      t.index :fingerprint, unique: true
      t.index [ :source, :start_at ]
    end

    create_table :import_runs do |t|
      t.string :source, null: false
      t.string :origin, null: false
      t.string :status, null: false, default: "pending"
      t.string :filename
      t.integer :records_seen, null: false, default: 0
      t.integer :records_imported, null: false, default: 0
      t.integer :records_skipped, null: false, default: 0
      t.text :error_message
      t.datetime :started_at
      t.datetime :finished_at
      t.timestamps

      t.index [ :source, :created_at ]
    end
  end
end
