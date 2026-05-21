module Api
  class OpenapiSpecBuilder
    def initialize(base_url: nil)
      @base_url = base_url
    end

    def build
      {
        openapi: "3.1.0",
        info: {
          title: "Zen Admin Base API",
          version: "1.0.0",
          description: "基于 Rails + JWT + Pundit 的可配置 API 服务"
        },
        servers: [ { url: resolved_base_url } ],
        tags: build_tags,
        paths: build_paths,
        components: {
          securitySchemes: {
            bearerAuth: {
              type: "http",
              scheme: "bearer",
              bearerFormat: "JWT"
            }
          },
          schemas: {
            Error: {
              type: "object",
              properties: {
                error: { type: "string" },
                code: { type: "string" },
                message: { type: "string" },
                requestId: { type: "string" },
                timestamp: { type: "string", format: "date-time" },
                details: { type: "object", additionalProperties: true }
              },
              required: %w[error code message requestId timestamp]
            },
            PaginationMeta: {
              type: "object",
              properties: {
                page: { type: "integer", minimum: 1 },
                perPage: { type: "integer", minimum: 1 },
                total: { type: "integer", minimum: 0 },
                totalPages: { type: "integer", minimum: 1 },
                hasPrev: { type: "boolean" },
                hasNext: { type: "boolean" }
              },
              required: %w[page perPage total totalPages hasPrev hasNext]
            }
          }
        }
      }
    end

    private

    attr_reader :base_url

    def resolved_base_url
      base_url.presence || "http://localhost:3000"
    end

    def build_tags
      base_tags = [
        { name: "system", description: "系统与健康检查" },
        { name: "auth", description: "认证与会话" }
      ]

      resource_tags = Api::ResourceRegistry.all.map do |entry|
        {
          name: "#{entry.version}.#{entry.route_key}",
          description: entry.description
        }
      end

      (base_tags + resource_tags).uniq { |item| item[:name] }
    end

    def build_paths
      paths = {
        "/api/v1/health" => {
          get: {
            tags: [ "system" ],
            summary: "健康检查",
            operationId: "healthCheck",
            responses: {
              "200" => {
                description: "服务可用",
                content: {
                  "application/json" => {
                    schema: {
                      type: "object",
                      properties: {
                        status: { type: "string", example: "ok" },
                        app: { type: "string" },
                        checked_at: { type: "string", format: "date-time" }
                      },
                      required: %w[status app checked_at]
                    }
                  }
                }
              }
            }
          }
        },
        "/api/v1/auth/login" => {
          post: {
            tags: [ "auth" ],
            summary: "登录并签发 JWT",
            operationId: "authLogin",
            requestBody: {
              required: true,
              content: {
                "application/json" => {
                  schema: {
                    type: "object",
                    properties: {
                      login: { type: "string", description: "用户名或邮箱" },
                      password: { type: "string", format: "password" }
                    },
                    required: %w[login password]
                  }
                }
              }
            },
            responses: {
              "200" => {
                description: "登录成功",
                content: {
                  "application/json" => {
                    schema: {
                      type: "object",
                      properties: {
                        token: { type: "string" },
                        tokenType: { type: "string", example: "Bearer" },
                        expiresAt: { type: "string", format: "date-time" },
                        refreshToken: { type: "string" },
                        refreshExpiresAt: { type: "string", format: "date-time" },
                        user: { type: "object", additionalProperties: true }
                      },
                      required: %w[token tokenType expiresAt refreshToken refreshExpiresAt user]
                    }
                  }
                }
              },
              "401" => error_response_schema("登录失败"),
              "429" => error_response_schema("请求频率过高")
            }
          }
        },
        "/api/v1/auth/refresh" => {
          post: {
            tags: [ "auth" ],
            summary: "刷新访问令牌",
            operationId: "authRefresh",
            requestBody: {
              required: true,
              content: {
                "application/json" => {
                  schema: {
                    type: "object",
                    properties: {
                      refreshToken: { type: "string" }
                    },
                    required: [ "refreshToken" ]
                  }
                }
              }
            },
            responses: {
              "200" => {
                description: "刷新成功",
                content: {
                  "application/json" => {
                    schema: {
                      type: "object",
                      properties: {
                        token: { type: "string" },
                        tokenType: { type: "string", example: "Bearer" },
                        expiresAt: { type: "string", format: "date-time" },
                        refreshToken: { type: "string" },
                        refreshExpiresAt: { type: "string", format: "date-time" },
                        user: { type: "object", additionalProperties: true }
                      },
                      required: %w[token tokenType expiresAt refreshToken refreshExpiresAt user]
                    }
                  }
                }
              },
              "401" => error_response_schema("刷新令牌无效或已过期"),
              "429" => error_response_schema("请求频率过高")
            }
          }
        },
        "/api/v1/auth/logout" => {
          delete: {
            tags: [ "auth" ],
            summary: "登出并吊销刷新令牌",
            operationId: "authLogout",
            requestBody: {
              required: false,
              content: {
                "application/json" => {
                  schema: {
                    type: "object",
                    properties: {
                      refreshToken: { type: "string" }
                    }
                  }
                }
              }
            },
            responses: {
              "204" => { description: "登出成功" }
            }
          }
        },
        "/api/v1/auth/me" => {
          get: {
            tags: [ "auth" ],
            summary: "当前登录用户",
            operationId: "authCurrentUser",
            security: [ { bearerAuth: [] } ],
            responses: {
              "200" => {
                description: "当前用户信息",
                content: {
                  "application/json" => {
                    schema: {
                      type: "object",
                      properties: {
                        user: { type: "object", additionalProperties: true }
                      },
                      required: [ "user" ]
                    }
                  }
              }
            },
              "401" => error_response_schema("未认证"),
              "429" => error_response_schema("请求频率过高")
            }
          }
        }
      }

      Api::ResourceRegistry.all.each do |entry|
        collection_path = "/api/#{entry.version}/#{entry.path}"
        member_path = "#{collection_path}/{id}"
        paths[collection_path] ||= {}
        paths[member_path] ||= {}

        add_collection_operations(paths[collection_path], entry)
        add_member_operations(paths[member_path], entry)
      end

      paths
    end

    def add_collection_operations(path_item, entry)
      path_item[:get] = resource_index_operation(entry) if entry.only.include?(:index)
      path_item[:post] = resource_create_operation(entry) if entry.only.include?(:create)
    end

    def add_member_operations(path_item, entry)
      path_item[:get] = resource_show_operation(entry) if entry.only.include?(:show)
      if entry.only.include?(:update)
        update_operation = resource_update_operation(entry)
        path_item[:patch] = update_operation
        path_item[:put] = update_operation
      end
      path_item[:delete] = resource_destroy_operation(entry) if entry.only.include?(:destroy)
    end

    def resource_index_operation(entry)
      {
        tags: [ resource_tag(entry) ],
        summary: "#{entry.name}列表",
        description: entry.description,
        operationId: "#{entry.version}_#{entry.route_key}_index",
        "x-fieldPermissions" => entry.field_permissions,
        parameters: index_parameters_for(entry),
        security: security_for(entry),
        responses: {
          "200" => {
            description: "查询成功",
            content: {
              "application/json" => {
                schema: {
                  type: "object",
                  properties: {
                    data: { type: "array", items: { type: "object", additionalProperties: true } },
                    meta: {
                      type: "object",
                      properties: {
                        pagination: { "$ref": "#/components/schemas/PaginationMeta" },
                        query: { type: "object", additionalProperties: true }
                      }
                    }
                  },
                  required: [ "data" ]
                }
              }
            }
          },
          "401" => error_response_schema("未认证"),
          "403" => error_response_schema("无权限"),
          "429" => error_response_schema("请求频率过高")
        }
      }
    end

    def resource_show_operation(entry)
      {
        tags: [ resource_tag(entry) ],
        summary: "#{entry.name}详情",
        description: entry.description,
        operationId: "#{entry.version}_#{entry.route_key}_show",
        "x-fieldPermissions" => entry.field_permissions,
        parameters: [ id_parameter ],
        security: security_for(entry),
        responses: {
          "200" => {
            description: "查询成功",
            content: {
              "application/json" => {
                schema: {
                  type: "object",
                  properties: {
                    data: { type: "object", additionalProperties: true }
                  },
                  required: [ "data" ]
                }
              }
            }
          },
          "401" => error_response_schema("未认证"),
          "403" => error_response_schema("无权限"),
          "404" => error_response_schema("资源不存在"),
          "429" => error_response_schema("请求频率过高")
        }
      }
    end

    def resource_create_operation(entry)
      {
        tags: [ resource_tag(entry) ],
        summary: "创建#{entry.name}",
        description: entry.description,
        operationId: "#{entry.version}_#{entry.route_key}_create",
        "x-fieldPermissions" => entry.field_permissions,
        security: security_for(entry),
        requestBody: resource_request_body(entry),
        responses: {
          "201" => {
            description: "创建成功",
            content: {
              "application/json" => {
                schema: {
                  type: "object",
                  properties: {
                    data: { type: "object", additionalProperties: true }
                  },
                  required: [ "data" ]
                }
              }
            }
          },
          "401" => error_response_schema("未认证"),
          "403" => error_response_schema("无权限"),
          "422" => error_response_schema("参数校验失败"),
          "429" => error_response_schema("请求频率过高")
        }
      }
    end

    def resource_update_operation(entry)
      {
        tags: [ resource_tag(entry) ],
        summary: "更新#{entry.name}",
        description: entry.description,
        operationId: "#{entry.version}_#{entry.route_key}_update",
        "x-fieldPermissions" => entry.field_permissions,
        parameters: [ id_parameter ],
        security: security_for(entry),
        requestBody: resource_request_body(entry),
        responses: {
          "200" => {
            description: "更新成功",
            content: {
              "application/json" => {
                schema: {
                  type: "object",
                  properties: {
                    data: { type: "object", additionalProperties: true }
                  },
                  required: [ "data" ]
                }
              }
            }
          },
          "401" => error_response_schema("未认证"),
          "403" => error_response_schema("无权限"),
          "404" => error_response_schema("资源不存在"),
          "422" => error_response_schema("参数校验失败"),
          "429" => error_response_schema("请求频率过高")
        }
      }
    end

    def resource_destroy_operation(entry)
      {
        tags: [ resource_tag(entry) ],
        summary: "删除#{entry.name}",
        description: entry.description,
        operationId: "#{entry.version}_#{entry.route_key}_destroy",
        "x-fieldPermissions" => entry.field_permissions,
        parameters: [ id_parameter ],
        security: security_for(entry),
        responses: {
          "204" => { description: "删除成功" },
          "401" => error_response_schema("未认证"),
          "403" => error_response_schema("无权限"),
          "404" => error_response_schema("资源不存在"),
          "429" => error_response_schema("请求频率过高")
        }
      }
    end

    def index_parameters_for(entry)
      parameters = []
      parameters << {
        name: "q",
        in: "query",
        required: false,
        description: "关键词搜索",
        schema: { type: "string" }
      } if entry.search_fields.present?

      if entry.sort_fields.present?
        parameters << {
          name: "sort_by",
          in: "query",
          required: false,
          description: "排序字段",
          schema: { type: "string", enum: entry.sort_fields }
        }
        parameters << {
          name: "sort_direction",
          in: "query",
          required: false,
          description: "排序方向",
          schema: { type: "string", enum: %w[asc desc] }
        }
      end

      parameters << {
        name: "page",
        in: "query",
        required: false,
        description: "页码",
        schema: { type: "integer", minimum: 1 }
      }
      parameters << {
        name: "per_page",
        in: "query",
        required: false,
        description: "每页数量",
        schema: { type: "integer", minimum: 1, maximum: entry.pagination[:max_per_page] }
      }

      filters_schema = filters_schema_for(entry)
      if filters_schema
        parameters << {
          name: "filters",
          in: "query",
          required: false,
          style: "deepObject",
          explode: true,
          description: "过滤条件",
          schema: filters_schema
        }
      end

      parameters
    end

    def filters_schema_for(entry)
      fields = entry.filter_fields
      return nil if fields.blank?

      properties = fields.each_with_object({}) do |field, hash|
        hash[field.fetch(:key)] = schema_for_filter_field(entry, field)
      end

      { type: "object", properties: properties }
    end

    def schema_for_filter_field(entry, field)
      key = field.fetch(:key)
      filter_type = field.fetch(:type).to_s
      column_type = entry.model.columns_hash[key]&.type
      base_schema = schema_for_column_type(column_type)

      return {
        type: "array",
        minItems: 2,
        maxItems: 2,
        items: range_filter_item_schema(column_type)
      } if filter_type == "date_range"

      return { type: "string" } if filter_type == "text"

      if field.fetch(:multiple)
        { type: "array", items: base_schema }
      else
        base_schema
      end
    end

    def range_filter_item_schema(column_type)
      if column_type == :date
        { type: "string", format: "date" }
      else
        { type: "string", format: "date-time" }
      end
    end

    def resource_request_body(entry)
      properties = entry.permit.each_with_object({}) do |field, hash|
        case field
        when Hash
          field.each do |key, value|
            hash[key.to_s] = schema_for_permit_value(value)
          end
        else
          key = field.to_s
          column_type = entry.model.columns_hash[key]&.type
          hash[key] = schema_for_column_type(column_type)
        end
      end

      param_key = entry.model.model_name.param_key
      {
        required: true,
        content: {
          "application/json" => {
            schema: {
              type: "object",
              properties: {
                param_key => {
                  type: "object",
                  properties: properties
                }
              },
              required: [ param_key ]
            }
          }
        }
      }
    end

    def schema_for_permit_value(value)
      return { type: "array", items: { type: "string" } } if value.is_a?(Array)

      { type: "object", additionalProperties: true }
    end

    def schema_for_column_type(column_type)
      case column_type
      when :integer
        { type: "integer" }
      when :float, :decimal
        { type: "number" }
      when :boolean
        { type: "boolean" }
      when :date
        { type: "string", format: "date" }
      when :datetime, :time
        { type: "string", format: "date-time" }
      else
        { type: "string" }
      end
    end

    def security_for(entry)
      return [] if entry.auth == false || entry.auth.to_s == "none"

      [ { bearerAuth: [] } ]
    end

    def resource_tag(entry)
      "#{entry.version}.#{entry.route_key}"
    end

    def id_parameter
      {
        name: "id",
        in: "path",
        required: true,
        schema: { type: "string" }
      }
    end

    def error_response_schema(description)
      {
        description: description,
        content: {
          "application/json" => {
            schema: {
              "$ref": "#/components/schemas/Error"
            }
          }
        }
      }
    end
  end
end
