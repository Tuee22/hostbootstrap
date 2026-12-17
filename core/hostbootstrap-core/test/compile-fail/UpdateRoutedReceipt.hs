module UpdateRoutedReceipt where

import HostBootstrap.Service.Routed (Receipt, receiptToken)

reissued :: Receipt -> Receipt
reissued issued = issued{receiptToken = undefined}
