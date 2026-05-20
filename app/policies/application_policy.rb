# frozen_string_literal: true

class ApplicationPolicy
  attr_reader :user, :record

  def initialize(user, record)
    @user = user
    @record = record
  end

  def index?
    permitted?(:read)
  end

  def show?
    permitted?(:read)
  end

  def create?
    permitted?(:create)
  end

  def new?
    create?
  end

  def update?
    permitted?(:update)
  end

  def edit?
    update?
  end

  def destroy?
    permitted?(:destroy)
  end

  class Scope
    def initialize(user, scope)
      @user = user
      @scope = scope
    end

    def resolve
      user ? scope.all : scope.none
    end

    private

    attr_reader :user, :scope
  end

  private

  def permitted?(action)
    return false unless user
    return true if user.super_admin?

    user.can_manage?(resource_key, action)
  end

  def resource_key
    record_class.name.demodulize.underscore.pluralize
  end

  def record_class
    record.is_a?(Class) ? record : record.class
  end
end
