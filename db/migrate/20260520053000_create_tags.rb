class CreateTags < ActiveRecord::Migration[8.1]
  def change
    create_table :tags do |t|
      t.string :name, null: false
      t.string :key, null: false
      t.string :color, null: false, default: "#0094ff"
      t.text :description

      t.timestamps
    end

    add_index :tags, :key, unique: true
  end
end
