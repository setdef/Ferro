# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module FormUrlencoded
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2016 The rust-url developers
    # SPDX-SnippetComment: the Target impls for String from form_urlencoded
    #   1.2.3 src/lib.rs:188-206
    #++

    module Target
      refine String do
        def as_mut_string
          raise FrozenError.new("can't modify frozen String: #{inspect}", receiver: self) if frozen?

          self
        end

        def finish
          self
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
