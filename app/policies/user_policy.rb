# frozen_string_literal: true

class UserPolicy < ApplicationPolicy
  def destroy?
    super && record != user
  end
end
